//! Les deux commandes courtes des sessions. `merja` attend et annule, sans rien lancer. `via-merja`
//! lance une commande par ses arguments, sans shell, ne rend que ce qui compte de sa sortie, et sort
//! avec son code.
//!
//! Deux noms, pour les autorisations : « toujours autoriser les commandes qui commencent par merja »
//! ne doit pas ouvrir toutes les autres.

use std::collections::VecDeque;
use std::ffi::{OsStr, OsString};
use std::fs::{File, OpenOptions};
use std::io::{IsTerminal, Read, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::os::unix::net::UnixStream;
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::path::{Path, PathBuf};
use std::process::{ExitCode, Stdio};
use std::time::{Duration, Instant, SystemTime};

use merja_protocol::waits::WaitEvent;
use rustix::process::{Pid, Signal, kill_process};
use tokio::signal::unix::{SignalKind, signal};

use crate::chat::hook;
use crate::dropbox;
use crate::language::{self, Said};
use crate::paths::Paths;
use crate::say;
use crate::usage::SESSION_VARIABLE;
use crate::util::{create_private_dir, random_hex, write_atomic};
use crate::waits::{self, Order, Reply, WaitCall};

/// En deçà, la sortie est rendue telle quelle ; le résumé ne la dépasse jamais.
const SHOWN: usize = 4_000;
const ERROR_LINES: usize = 40;
const TAIL_LINES: usize = 20;
const LINE_SHOWN: usize = 200;
const LINE_READ: usize = 4_096;
/// Au-delà, le journal n'est plus écrit.
const MAX_LOG: u64 = 100 << 20;
const KEPT: Duration = Duration::from_secs(7 * 24 * 3600);
/// La commande finie, ce qu'un programme laissé en fond écrit encore n'est pas attendu.
const IDLE: Duration = Duration::from_millis(300);
const DRAIN: Duration = Duration::from_secs(2);
const ANSWER_LIMIT: Duration = Duration::from_secs(60);
/// Demande d'un nouveau sujet : octets lus, puis caractères gardés.
const TOPIC_READ: u64 = 32 * 1024;
const TOPIC_REQUEST: usize = 8_000;

const HELP: Said = Said {
    fr: "\
merja wait checks 12 | port 3000 | session nom  [--minutes N]
merja cancel ID
merja topic <<'FIN'               demande sans rapport : une ligne de titre, puis la demande
via-merja commande args…          sortie abrégée, code conservé
via-merja --later commande args…  Merja écrit à la fin",
    en: "\
merja wait checks 12 | port 3000 | session name  [--minutes N]
merja cancel ID
merja topic <<'END'               unrelated request: a title line, then the request
via-merja command args…           short output, exit code kept
via-merja --later command args…   Merja writes when it ends",
};

pub const WAITER: &str = "merja";
pub const LAUNCHER: &str = "via-merja";

/// Journaux des lancements d'une session.
#[must_use]
pub fn runs(paths: &Paths, session: &str) -> PathBuf {
    paths.state().join("runs").join(session)
}

pub fn forget(paths: &Paths, session: &str) {
    let _ = std::fs::remove_dir_all(runs(paths, session));
}

/// Efface les journaux anciens d'un dossier, sans suivre de lien.
pub fn sweep_folder(folder: &Path) {
    let Some(limit) = SystemTime::now().checked_sub(KEPT) else { return };
    for entry in std::fs::read_dir(folder).into_iter().flatten().flatten() {
        let data = entry.metadata();
        if data.is_ok_and(|data| data.is_file() && data.modified().is_ok_and(|at| at < limit)) {
            let _ = std::fs::remove_file(entry.path());
        }
    }
}

pub fn sweep(paths: &Paths) {
    let root = paths.state().join("runs");
    for session in std::fs::read_dir(root).into_iter().flatten().flatten() {
        if session.file_type().is_ok_and(|kind| kind.is_dir()) {
            sweep_folder(&session.path());
            // Ne part que vide.
            let _ = std::fs::remove_dir(session.path());
        }
    }
}

fn session() -> Option<String> {
    let session = std::env::var(SESSION_VARIABLE).ok()?;
    let plain = session.bytes().all(|byte| byte.is_ascii_alphanumeric() || byte == b'-');
    (plain && !session.is_empty()).then_some(session)
}

fn drop_folder() -> Option<PathBuf> {
    let folder = PathBuf::from(std::env::var_os(dropbox::VARIABLE)?);
    (folder.is_absolute() && folder.is_dir()).then_some(folder)
}

/// Chemin par lequel l'agent a répondu.
#[derive(Debug, PartialEq, Eq)]
enum Way {
    Socket,
    /// La socket est refusée : bac à sable.
    Drop,
}

fn send(order: Order) -> Result<(Reply, Way), String> {
    let unknown = Said {
        fr: "Cette session n'a pas été ouverte par Merja.",
        en: "This session was not opened by Merja.",
    };
    let session = session().ok_or(unknown.now())?;
    let paths = Paths::from_env().map_err(|error| error.to_string())?;
    let silent =
        || Said { fr: "Merja n'a pas répondu.", en: "Merja did not answer." }.now().to_owned();
    if let Ok(stream) = UnixStream::connect(paths.admin_socket()) {
        let body = serde_json::to_vec(&WaitCall { session, order }).map_err(|e| e.to_string())?;
        let _ = stream.set_read_timeout(Some(ANSWER_LIMIT));
        let answer = hook::post(stream, waits::ROUTE, &body).ok_or_else(silent)?;
        return Ok((serde_json::from_slice(&answer).map_err(|_| silent())?, Way::Socket));
    }
    let folder = drop_folder().ok_or_else(silent)?;
    let stem = random_hex(16).map_err(|error| error.to_string())?;
    let (request, reply) = (folder.join(format!("{stem}.req")), folder.join(format!("{stem}.rep")));
    let body = serde_json::to_vec(&order).map_err(|error| error.to_string())?;
    write_atomic(&request, &body).map_err(|error| error.to_string())?;
    let start = Instant::now();
    while start.elapsed() < ANSWER_LIMIT {
        if let Ok(answer) = std::fs::read(&reply) {
            let _ = std::fs::remove_file(&reply);
            return Ok((serde_json::from_slice(&answer).map_err(|_| silent())?, Way::Drop));
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    let _ = std::fs::remove_file(request);
    Err(silent())
}

fn say(text: &str) {
    let _ = writeln!(std::io::stdout(), "{text}");
}

fn complain(text: &str) -> ExitCode {
    let _ = writeln!(std::io::stderr(), "merja: {text}");
    ExitCode::FAILURE
}

fn answered(order: Order) -> ExitCode {
    match send(order) {
        Ok((reply, _)) if reply.ok => {
            say(&reply.text);
            ExitCode::SUCCESS
        }
        Ok((reply, _)) => complain(&reply.text),
        Err(error) => complain(&error),
    }
}

fn usage() -> ExitCode {
    let _ = writeln!(std::io::stderr(), "{}", HELP.now());
    ExitCode::from(2)
}

/// Ces commandes sont des processus à part, sans requête : la langue notée par l'agent.
fn restore_language() {
    if let Ok(paths) = Paths::from_env() {
        language::restore(&paths);
    }
}

/// `--minutes N`, ou rien.
fn minutes(words: &[OsString]) -> Option<Option<u32>> {
    match words {
        [] => Some(None),
        [flag, value] if flag == "--minutes" => value.to_str()?.parse().ok().map(Some),
        _ => None,
    }
}

pub fn main(arguments: &[OsString]) -> ExitCode {
    restore_language();
    let first = arguments.first().and_then(|word| word.to_str());
    match (first, arguments.get(1..).unwrap_or_default()) {
        (None | Some("help" | "--help" | "-h"), _) | (Some("wait"), []) => {
            say(HELP.now());
            ExitCode::SUCCESS
        }
        (Some(_), [flag]) if flag == "--help" || flag == "-h" => {
            say(HELP.now());
            ExitCode::SUCCESS
        }
        (Some("wait"), [event, target, rest @ ..]) => {
            let event = match event.to_str() {
                Some("checks") => WaitEvent::Checks,
                Some("port") => WaitEvent::Port,
                Some("session") => WaitEvent::Session,
                _ => return usage(),
            };
            let (Some(target), Some(minutes)) = (target.to_str(), minutes(rest)) else {
                return usage();
            };
            answered(Order::Wait { event, target: target.to_owned(), minutes })
        }
        // Tout sur l'entrée standard : écrite dans la commande, la demande passerait par le shell, qui
        // exécuterait ce qu'elle cite entre accents graves.
        (Some("topic"), []) => {
            let mut request = Vec::new();
            let input = std::io::stdin();
            if input.is_terminal() || input.take(TOPIC_READ).read_to_end(&mut request).is_err() {
                return usage();
            }
            let said = String::from_utf8_lossy(&request);
            let Some((title, request)) = said.trim_start().split_once('\n') else {
                return usage();
            };
            // Bornée ici aussi : un dépôt refuse un fichier trop gros.
            let request: String = request.trim().chars().take(TOPIC_REQUEST).collect();
            answered(Order::Topic { title: title.trim().to_owned(), request })
        }
        (Some("cancel"), [id]) => match id.to_str() {
            Some(id) => answered(Order::Cancel { id: id.to_owned() }),
            None => usage(),
        },
        _ => usage(),
    }
}

/// `via-merja [--later [--minutes N]] [--] commande args…`
pub fn launch(arguments: &[OsString]) -> ExitCode {
    restore_language();
    let (mut rest, mut after, mut limit, mut detached) = (arguments, false, None, None);
    let command = loop {
        match rest {
            [flag, command @ ..] if flag == "--" => break command,
            [flag, more @ ..] if flag == "--later" => (after, rest) = (true, more),
            [flag, value, more @ ..] if flag == "--minutes" => {
                let Some(Some(minutes)) = minutes(&[flag.clone(), value.clone()]) else {
                    return usage();
                };
                (limit, rest) = (Some(minutes), more);
            }
            // Le processus détaché par `--later`.
            [flag, id, more @ ..] if flag == "--as" => (detached, rest) = (id.to_str(), more),
            [flag, ..] if flag.to_string_lossy().starts_with('-') => return usage(),
            command => break command,
        }
    };
    if command.is_empty() {
        return usage();
    }
    match (after, detached) {
        (true, _) => later(command, limit),
        (false, Some(id)) => run(command, Some(id), true),
        (false, None) => run(command, random_hex(8).ok().as_deref(), false),
    }
}

fn later(command: &[OsString], minutes: Option<u32>) -> ExitCode {
    let Ok(id) = random_hex(8) else {
        return complain(Said { fr: "pas de nombres aléatoires", en: "no random numbers" }.now());
    };
    let label: Vec<_> = command.iter().map(|word| word.to_string_lossy()).collect();
    let label = waits::clean(&label.join(" "), 60);
    let named = folders()
        .into_iter()
        .find(|folder| write_atomic(&folder.join(format!("{id}.name")), label.as_bytes()).is_ok());
    if named.is_none() {
        return complain(
            Said {
                fr: "aucun dossier où noter ce lancement : lance-le sans --later",
                en: "no folder to record this run in: run it without --later",
            }
            .now(),
        );
    }
    let order = Order::Wait { event: WaitEvent::Command, target: id.clone(), minutes };
    let way = match send(order) {
        Ok((reply, way)) if reply.ok => way,
        Ok((reply, _)) => return complain(&reply.text),
        Err(error) => return complain(&error),
    };
    if way == Way::Drop {
        say(
            Said { fr: "Bac à sable : la commande reste au premier plan, garde-la ouverte. Merja t'écrira à la fin.", en: "Sandbox: the command stays in the foreground, keep it open. Merja will write when it ends." }.now(),
        );
        return run(command, Some(&id), false);
    }
    let detached = std::env::current_exe().and_then(|binary| {
        std::process::Command::new(binary)
            .arg0(LAUNCHER)
            .args(["--as", &id, "--"])
            .args(command)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .process_group(0)
            .spawn()
    });
    match detached {
        Ok(_) => {
            say(Said {
                fr: "Lancée en arrière-plan. Finis ton tour : Merja t'écrira à la fin.",
                en: "Started in the background. End your turn: Merja will write when it ends.",
            }
            .now());
            ExitCode::SUCCESS
        }
        Err(error) => complain(&error.to_string()),
    }
}

/// Où écrire : l'état de Merja, sinon le dépôt de la session, seul accessible d'un bac à sable.
fn folders() -> Vec<PathBuf> {
    let session = session().unwrap_or_else(|| "manual".to_owned());
    let own = Paths::from_env().ok().map(|paths| runs(&paths, &session));
    let dropped = drop_folder().map(|folder| folder.join("runs"));
    own.into_iter().chain(dropped).collect()
}

struct Log {
    file: File,
    path: PathBuf,
    written: u64,
    cut: bool,
}

fn create_log(id: &str) -> Option<Log> {
    folders().into_iter().find_map(|folder| {
        create_private_dir(&folder).ok()?;
        let path = folder.join(format!("{id}.log"));
        let file = OpenOptions::new().write(true).create_new(true).mode(0o600).open(&path).ok()?;
        Some(Log { file, path, written: 0, cut: false })
    })
}

/// Ce qui sera montré d'une sortie, lu au fil de l'eau.
#[derive(Default)]
struct Digest {
    bytes: u64,
    head: Vec<u8>,
    line: Vec<u8>,
    lines: u64,
    errors: Vec<String>,
    tail: VecDeque<String>,
}

/// Couleurs et autres séquences de terminal retirées.
fn plain(text: &str) -> String {
    let mut kept = String::with_capacity(text.len());
    let mut chars = text.chars();
    while let Some(c) = chars.next() {
        if c != '\x1b' {
            kept.push(c);
            continue;
        }
        match chars.next() {
            Some('[') => {
                chars.by_ref().find(|c| matches!(c, '\x40'..='\x7e'));
            }
            Some(']') => {
                chars.by_ref().find(|c| matches!(c, '\x07' | '\\'));
            }
            _ => {}
        }
    }
    kept
}

fn looks_wrong(line: &str) -> bool {
    let low = line.to_lowercase();
    [
        "error",
        "erreur",
        "failed",
        "failure",
        "échec",
        "panic",
        "fatal",
        "exception",
        "not ok",
        "✗",
        "✘",
    ]
    .iter()
    .any(|word| low.contains(word))
}

impl Digest {
    fn push(&mut self, chunk: &[u8]) {
        self.bytes += chunk.len() as u64;
        let room = (SHOWN + 1).saturating_sub(self.head.len());
        self.head.extend_from_slice(&chunk[..chunk.len().min(room)]);
        for byte in chunk {
            if *byte == b'\n' {
                self.end_line();
            } else if self.line.len() < LINE_READ {
                self.line.push(*byte);
            }
        }
    }

    fn end_line(&mut self) {
        let read = std::mem::take(&mut self.line);
        let text = plain(&String::from_utf8_lossy(&read));
        // Une barre de progression réécrit sa ligne : seul le dernier état compte.
        let text = text.trim_end_matches('\r').rsplit('\r').next().unwrap_or_default();
        let line: String = text.chars().take(LINE_SHOWN).collect();
        self.lines += 1;
        if self.errors.len() < ERROR_LINES && looks_wrong(text) {
            self.errors.push(line.clone());
        }
        self.tail.push_back(line);
        if self.tail.len() > TAIL_LINES {
            self.tail.pop_front();
        }
    }

    /// La sortie telle quelle si elle est courte, sinon son résumé.
    fn render(mut self, code: u8, seconds: u64, log: &Log) -> String {
        if self.bytes <= SHOWN as u64 {
            return plain(&String::from_utf8_lossy(&self.head));
        }
        if !self.line.is_empty() {
            self.end_line();
        }
        let head = say!(fr: "[merja] code {code}, {seconds} s, {} lignes\n", en: "[merja] code {code}, {seconds} s, {} lines\n", self.lines);
        let cut = Said { fr: " (coupé à 100 Mo)", en: " (cut at 100 MB)" };
        let cut = if log.cut { cut.now() } else { "" };
        let foot = say!(fr: "Journal{cut} : {}\n", en: "Log{cut}: {}\n", log.path.display());
        let room = SHOWN.saturating_sub(head.chars().count() + foot.chars().count() + 20);
        // La fin d'abord : c'est elle qui conclut. Les erreurs prennent le reste.
        let mut tail: Vec<&String> = Vec::new();
        let mut used = 0;
        for line in self.tail.iter().rev() {
            let size = line.chars().count() + 1;
            if used + size > room * 3 / 5 {
                break;
            }
            used += size;
            tail.push(line);
        }
        let mut errors: Vec<&String> = Vec::new();
        for line in &self.errors {
            let size = line.chars().count() + 1;
            if used + size > room {
                break;
            }
            used += size;
            errors.push(line);
        }
        let mut shown = head;
        if !errors.is_empty() {
            shown += Said { fr: "Erreurs :\n", en: "Errors:\n" }.now();
            errors.iter().for_each(|line| shown += &format!("{line}\n"));
        }
        shown += Said { fr: "Fin :\n", en: "End:\n" }.now();
        tail.iter().rev().for_each(|line| shown += &format!("{line}\n"));
        shown + &foot
    }
}

/// `via-merja "npm test"` : une commande entière entre guillemets, que son shell aurait découpée.
/// **Constaté** avec Vibe. Le shell de l'agent a déjà accepté cette ligne : rien de plus n'est permis.
fn quoted(command: &[OsString]) -> Option<[OsString; 3]> {
    let [line] = command else { return None };
    let whole = line.to_str().is_some_and(|line| line.trim().contains(char::is_whitespace));
    (whole && !Path::new(line).exists()).then(|| ["sh".into(), "-c".into(), line.clone()])
}

/// Lance la commande, et rend son code de sortie. `quiet` : détachée, rien n'est affiché.
fn run(command: &[OsString], id: Option<&str>, quiet: bool) -> ExitCode {
    let line = quoted(command);
    let command = line.as_ref().map_or(command, |line| line.as_slice());
    let id = id.filter(|id| !id.is_empty() && id.bytes().all(|byte| byte.is_ascii_hexdigit()));
    let log = id.and_then(create_log);
    let Ok(runtime) = tokio::runtime::Builder::new_current_thread().enable_all().build() else {
        return complain(
            Said {
                fr: "le moteur asynchrone n'a pas démarré",
                en: "the async runtime did not start",
            }
            .now(),
        );
    };
    let end = log.as_ref().map(|log| log.path.with_extension("end"));
    let start = Instant::now();
    let (code, shown) = runtime.block_on(execute(command, log, start));
    if let Some(end) = end {
        let state = serde_json::json!({ "code": code, "seconds": start.elapsed().as_secs() });
        let _ = write_atomic(&end, state.to_string().as_bytes());
    }
    if !quiet {
        let mut out = std::io::stdout();
        let _ = out.write_all(shown.as_bytes()).and_then(|()| out.flush());
    }
    ExitCode::from(code)
}

fn exit_code(status: std::process::ExitStatus) -> u8 {
    let code = status.code().or_else(|| status.signal().map(|signal| 128 + signal));
    code.and_then(|code| u8::try_from(code).ok()).unwrap_or(1)
}

fn forward(child: Option<u32>, with: Signal) {
    let pid = child.and_then(|id| i32::try_from(id).ok()).and_then(Pid::from_raw);
    if let Some(pid) = pid {
        let _ = kill_process(pid, with);
    }
}

/// Le journal ne suit plus : ce qu'il a déjà est montré, la suite passera telle quelle.
fn give_up(log: &Log, chunk: &[u8]) {
    let mut out = std::io::stdout();
    if let Ok(file) = File::open(&log.path) {
        let _ = std::io::copy(&mut file.take(log.written), &mut out);
    }
    let _ = out.write_all(chunk).and_then(|()| out.flush());
}

/// Rend le code de sortie et ce qu'il reste à afficher.
async fn execute(command: &[OsString], mut log: Option<Log>, start: Instant) -> (u8, String) {
    let Some((program, args)) = command.split_first() else { return (2, String::new()) };
    let interrupt = signal(SignalKind::interrupt());
    let terminate = signal(SignalKind::terminate());
    let (Ok(mut interrupt), Ok(mut terminate)) = (interrupt, terminate) else {
        return (
            1,
            Said {
                fr: "merja: les signaux ne peuvent pas être suivis\n",
                en: "merja: signals cannot be watched\n",
            }
            .now()
            .to_owned(),
        );
    };
    // Au premier plan d'un terminal, la commande reçoit déjà Ctrl-C elle-même.
    let foreground = rustix::termios::tcgetpgrp(std::io::stdin())
        .is_ok_and(|group| group == rustix::process::getpgrp());

    let mut child = tokio::process::Command::new(program);
    child.args(args);
    let mut pipe = None;
    if log.is_some()
        && let Ok((reader, writer)) = std::io::pipe()
        && let Ok(errors) = writer.try_clone()
    {
        child.stdout(writer).stderr(errors);
        pipe = Some(reader);
    }
    let spawned = child.spawn();
    // Elle garde les bouts d'écriture : sans la lâcher, la sortie n'aurait pas de fin.
    drop(child);
    let mut child = match spawned {
        Ok(child) => child,
        Err(error) => {
            let code = if error.kind() == std::io::ErrorKind::NotFound { 127 } else { 126 };
            let name = OsStr::to_string_lossy(program);
            let _ = writeln!(std::io::stderr(), "merja: {name}: {error}");
            return (code, String::new());
        }
    };
    let (sender, mut chunks) = tokio::sync::mpsc::channel::<Vec<u8>>(16);
    let reading = pipe.is_some();
    if let Some(mut pipe) = pipe {
        std::thread::spawn(move || {
            let mut buffer = [0; 8192];
            while let Ok(read @ 1..) = pipe.read(&mut buffer) {
                if sender.blocking_send(buffer[..read].to_vec()).is_err() {
                    break;
                }
            }
        });
    }

    let mut digest = Digest::default();
    let mut passing = false;
    let mut open = reading;
    let mut status = None;
    let mut deadline = None;
    while status.is_none() || open {
        tokio::select! {
            chunk = chunks.recv(), if open => match chunk {
                None => open = false,
                Some(chunk) if passing => {
                    let mut out = std::io::stdout();
                    let _ = out.write_all(&chunk).and_then(|()| out.flush());
                }
                Some(chunk) => {
                    if let Some(log) = log.as_mut() {
                        if log.written + chunk.len() as u64 > MAX_LOG {
                            log.cut = true;
                        } else if log.file.write_all(&chunk).is_ok() {
                            log.written += chunk.len() as u64;
                        } else {
                            give_up(log, &chunk);
                            passing = true;
                        }
                    }
                    digest.push(&chunk);
                }
            },
            ended = child.wait(), if status.is_none() => {
                status = Some(ended.map_or(1, exit_code));
                deadline = Some(tokio::time::Instant::now() + DRAIN);
            }
            () = tokio::time::sleep(IDLE), if status.is_some() => break,
            _ = interrupt.recv() => if !foreground { forward(child.id(), Signal::INT) },
            _ = terminate.recv() => forward(child.id(), Signal::TERM),
        }
        if deadline.is_some_and(|deadline| tokio::time::Instant::now() >= deadline) {
            break;
        }
    }
    let code = status.unwrap_or(1);
    let shown = match log {
        Some(log) if !passing => digest.render(code, start.elapsed().as_secs(), &log),
        _ => String::new(),
    };
    (code, shown)
}

#[cfg(test)]
mod tests;
