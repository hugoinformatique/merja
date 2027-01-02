use crate::language::{Language, speaking};
use std::io;
use std::os::unix::fs::PermissionsExt;

use futures_util::stream;

use super::*;

fn chunks(parts: &[&[u8]]) -> impl Stream<Item = io::Result<Bytes>> + Unpin {
    let parts: Vec<io::Result<Bytes>> =
        parts.iter().map(|part| Ok(Bytes::copy_from_slice(part))).collect();
    stream::iter(parts)
}

async fn put(paths: &Paths, session: &str, name: &str, data: &[u8]) -> ApiResult<SavedFile> {
    save(paths, session, name, chunks(&[data]), LIMITS).await
}

fn path(paths: &Paths, session: &str, saved: &SavedFile) -> PathBuf {
    find(paths, session, std::slice::from_ref(&saved.id)).unwrap().remove(0).into()
}

/// Tout ce qui reste sous une session, fichiers et dossiers.
fn left(paths: &Paths, session: &str) -> usize {
    std::fs::read_dir(root(paths).join(session)).map_or(0, Iterator::count)
}

#[test]
fn hostile_names_are_made_harmless() {
    for (given, kept) in [
        ("rapport.pdf", "rapport.pdf"),
        ("Devis été 2026.xlsx", "Devis été 2026.xlsx"),
        ("../../.ssh/authorized_keys", "authorized_keys"),
        ("..\\..\\x.sh", "x.sh"),
        ("/etc/passwd", "passwd"),
        ("-rf", "rf"),
        ("--help.txt", "help.txt"),
        (".bashrc", "bashrc"),
        ("a\nb\r\u{1b}[2J.txt", "ab[2J.txt"),
        ("fac\u{202e}fdp.exe", "facfdp.exe"),
        ("a..b...c", "a.b.c"),
        ("..", "fichier"),
        ("", "fichier"),
        ("dossier/", "fichier"),
    ] {
        assert_eq!(clean(given), kept, "{given:?}");
    }
    let long = clean(&format!("{}.pdf", "é".repeat(400)));
    assert!(long.len() <= MAX_NAME && long.ends_with(".pdf"), "{long}");
}

#[tokio::test]
async fn a_file_is_private_and_kept_for_its_session_only() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    let saved = put(&paths, "s1", "../note.txt", b"bonjour").await.unwrap();
    assert_eq!((saved.name.as_str(), saved.size), ("note.txt", 7));
    let kept = path(&paths, "s1", &saved);
    assert!(kept.starts_with(root(&paths).join("s1")) && kept.ends_with("note.txt"));
    assert_eq!(std::fs::read(&kept).unwrap(), b"bonjour");
    let mode = |path: &Path| std::fs::metadata(path).unwrap().permissions().mode() & 0o777;
    assert_eq!((mode(&kept), mode(kept.parent().unwrap())), (0o600, 0o700));
    for (session, id) in [
        ("s2", saved.id.as_str()),
        ("s1", "../s1"),
        ("s1", ".."),
        ("s1", "."),
        ("s1", ""),
        ("s1", "/etc"),
        ("s1", "abcdef"),
    ] {
        let code = find(&paths, session, &[id.to_owned()]).unwrap_err().code;
        assert_eq!(code, "file_not_found", "{id}");
    }
    let many = vec![saved.id.clone(); MAX_PER_MESSAGE + 1];
    assert_eq!(find(&paths, "s1", &many).unwrap_err().code, "too_many_files");
    forget(&paths, "s1");
    assert!(find(&paths, "s1", &[saved.id]).is_err());
}

#[tokio::test]
async fn the_same_name_twice_keeps_both() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    let first = put(&paths, "s1", "a.csv", b"un").await.unwrap();
    let second = put(&paths, "s1", "a.csv", b"deux").await.unwrap();
    assert_ne!(first.id, second.id);
    assert_eq!(std::fs::read(path(&paths, "s1", &first)).unwrap(), b"un");
    assert_eq!(std::fs::read(path(&paths, "s1", &second)).unwrap(), b"deux");
}

#[tokio::test]
async fn too_big_a_file_or_session_leaves_nothing() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    let small = Limits { file: 8, session: 12 };
    let send = async |parts: &[&[u8]]| save(&paths, "s1", "x", chunks(parts), small).await;
    assert_eq!(send(&[b"12345", b"6789"]).await.unwrap_err().code, "file_too_large");
    assert_eq!(left(&paths, "s1"), 0);
    send(&[b"12345678"]).await.unwrap();
    assert_eq!(send(&[b"12", b"345"]).await.unwrap_err().code, "session_files_full");
    assert_eq!(left(&paths, "s1"), 1);
    send(&[b"1234"]).await.unwrap();
    assert_eq!(send(&[b"1"]).await.unwrap_err().code, "session_files_full");
    assert_eq!(left(&paths, "s1"), 2);
}

#[tokio::test]
async fn an_interrupted_upload_leaves_nothing() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    let broken =
        stream::iter(vec![Ok(Bytes::from_static(b"debut")), Err(io::Error::other("coupure"))]);
    let error = save(&paths, "s1", "x", broken, LIMITS).await.unwrap_err();
    assert_eq!(error.code, "upload_interrupted");
    assert_eq!(left(&paths, "s1"), 0);

    // La requête abandonnée en plein envoi : rien ne revient dire qu'elle a échoué.
    let stalled = chunks(&[b"debut"]).chain(stream::pending());
    let sending = save(&paths, "s1", "x", stalled, LIMITS);
    assert!(tokio::time::timeout(Duration::from_millis(100), sending).await.is_err());
    assert_eq!(left(&paths, "s1"), 0);
}

#[tokio::test]
async fn paths_follow_the_text_one_per_line() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    let one = put(&paths, "s1", "a.pdf", b"a").await.unwrap();
    let two = put(&paths, "s1", "b.pdf", b"b").await.unwrap();
    let (first, second) = (path(&paths, "s1", &one), path(&paths, "s1", &two));
    let both = format!("{}\n{}", first.display(), second.display());
    let ids = [one.id.clone(), two.id];
    assert_eq!(attach(&paths, "s1", "lis\n", &ids).unwrap(), format!("lis\n{both}"));
    assert_eq!(attach(&paths, "s1", " ", &ids).unwrap(), format!("Fichiers joints :\n{both}"));
    let alone = attach(&paths, "s1", "", &[one.id]).unwrap();
    assert_eq!(alone, format!("Fichier joint :\n{}", first.display()));
    assert_eq!(attach(&paths, "s1", "seul", &[]).unwrap(), "seul");
}

#[tokio::test]
async fn old_files_are_swept() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    let old = put(&paths, "s1", "a", b"a").await.unwrap();
    let new = put(&paths, "s2", "b", b"b").await.unwrap();
    let file = std::fs::File::options().write(true).open(path(&paths, "s1", &old)).unwrap();
    file.set_modified(SystemTime::now() - KEPT - Duration::from_secs(60)).unwrap();
    sweep(&paths);
    assert!(find(&paths, "s1", &[old.id]).is_err());
    assert!(!root(&paths).join("s1").exists());
    assert!(path(&paths, "s2", &new).exists());
}

#[tokio::test]
async fn a_pdf_never_holds_the_upload_and_its_text_goes_before_it() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    std::fs::create_dir_all(paths.binary().parent().unwrap()).unwrap();
    // Un lecteur qui met cinq secondes.
    let stuck = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/pdf/stuck.sh");
    std::os::unix::fs::symlink(stuck, paths.binary()).unwrap();
    let start = std::time::Instant::now();
    let saved = put(&paths, "s1", "devis", b"%PDF-1.4").await.unwrap();
    let waited = start.elapsed();
    assert!(waited >= pdf::ON_UPLOAD && waited < Duration::from_secs(4), "{waited:?}");
    assert_eq!(saved.text, None);
    let original = path(&paths, "s1", &saved);
    let ids = [saved.id.clone()];
    let alone = attach(&paths, "s1", "lis", &ids).unwrap();
    assert_eq!(alone, format!("lis\n{}", original.display()));

    settle(&paths, "s1", &ids).await;
    let text = pdf::beside(&original);
    let both = format!(
        "{}\n{} (original, seulement si le texte ne suffit pas)",
        text.display(),
        original.display()
    );
    assert_eq!(attach(&paths, "s1", "lis", &ids).unwrap(), format!("lis\n{both}"));
    assert_eq!(attach(&paths, "s1", "", &ids).unwrap(), format!("Fichier joint :\n{both}"));
    assert_eq!(path(&paths, "s1", &saved), original, "l'original reste le fichier de l'envoi");
    assert_eq!(used(&folder(&paths, "s1")), 8 + std::fs::metadata(&text).unwrap().len());

    // Le texte, plus récent, part avec l'original.
    let file = std::fs::File::options().write(true).open(&original).unwrap();
    file.set_modified(SystemTime::now() - KEPT - Duration::from_secs(60)).unwrap();
    sweep(&paths);
    assert!(!text.exists() && find(&paths, "s1", &ids).is_err());
}

#[tokio::test]
async fn a_pdf_without_text_is_said_after_its_path() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    let scan = put(&paths, "s1", "plan.bin", b"x").await.unwrap();
    let original = path(&paths, "s1", &scan);
    std::fs::write(original.with_file_name(".no-text"), b"").unwrap();
    let ids = [scan.id];
    let listed = format!("{} (aucun texte à extraire, à ouvrir tel quel)", original.display());
    assert_eq!(attach(&paths, "s1", "lis", &ids).unwrap(), format!("lis\n{listed}"));
    let alone = attach(&paths, "s1", "", &ids).unwrap();
    assert_eq!(alone, format!("Fichier joint :\n{listed}"));
}

#[tokio::test]
async fn a_markdown_file_sent_by_the_user_is_not_taken_for_extracted_text() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    let notes = put(&paths, "s1", "devis.pdf.md", b"mes notes").await.unwrap();
    let original = path(&paths, "s1", &notes);
    assert!(original.ends_with("devis.pdf.md") && notes.text.is_none());
    let sent = attach(&paths, "s1", "lis", &[notes.id]).unwrap();
    assert_eq!(sent, format!("lis\n{}", original.display()));
}

#[tokio::test]
async fn a_message_of_files_alone_is_announced_in_english() {
    let home = tempfile::tempdir().unwrap();
    let paths = Paths::at(home.path());
    let ids = [put(&paths, "s1", "a.txt", b"a").await.unwrap().id];
    let sent = speaking(Language::En, || attach(&paths, "s1", "", &ids)).unwrap();
    assert!(sent.starts_with("Attached file:\n"), "{sent}");
}
