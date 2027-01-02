//! Les journaux sont fabriqués d'après ceux de chaque outil, et lus par son vrai lecteur.

use std::path::{Path, PathBuf};
use std::process::Command;

use merja_protocol::chat::ChatItem;
use merja_protocol::proofs::{Proof, ProofKind, ProofState, Proofs};
use serde_json::{Value, json};

use super::shell::checks;
use super::{Project, RUN, assemble, project, request, same_request};
use crate::chat::Position;
use crate::chat::claude::Parser;
use crate::chat::codex;
use crate::chat::reader::{Gemini, Reader, Vibe};
use crate::chat::thread::Thread;

const CWD: &str = "/work/app";
/// Heure de la modification ; chaque appel suivant vient une minute plus tard.
const EDIT_MS: i64 = 1_800_000_000_000;

use ProofState::{Failed, NotRun, Passed, Running, Stale, Unconfirmed};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Tool {
    Claude,
    Codex,
    Vibe,
    Gemini,
}

const TOOLS: [Tool; 4] = [Tool::Claude, Tool::Codex, Tool::Vibe, Tool::Gemini];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum End {
    Code(i32),
    Interrupted,
    Background,
}

#[derive(Debug, Clone)]
enum Call {
    Ask,
    Edit(&'static str),
    Run(String, End, &'static str),
}

fn run(command: &str, end: End, output: &'static str) -> Call {
    Call::Run(command.to_owned(), end, output)
}

fn iso(at: i64) -> String {
    jiff::Timestamp::from_millisecond(at).unwrap().to_string()
}

fn when(index: usize) -> i64 {
    EDIT_MS - 60_000 + i64::try_from(index).unwrap() * 60_000
}

fn items(thread: &Thread) -> Vec<ChatItem> {
    thread.page(&Position::default()).items
}

fn claude(calls: &[Call]) -> Vec<ChatItem> {
    let (mut parser, mut thread) = (Parser::new(Path::new(CWD)), Thread::default());
    let mut line = |record: Value| parser.line(&record, &mut thread, &mut Vec::new());
    for (index, call) in calls.iter().enumerate() {
        let (at, id) = (iso(when(index)), format!("c{index}"));
        let used = |name: &str, input: Value| {
            json!({ "type": "assistant", "uuid": format!("a{index}"), "timestamp": at,
                "cwd": CWD, "message": { "id": format!("m{index}"), "content": [
                    { "type": "tool_use", "id": id, "name": name, "input": input }] } })
        };
        let result = |content: String, error: bool, details: Value| {
            json!({ "type": "user", "uuid": format!("r{index}"), "timestamp": at,
                "toolUseResult": details, "message": { "content": [
                    { "type": "tool_result", "tool_use_id": id, "content": content,
                      "is_error": error }] } })
        };
        match call {
            Call::Ask => line(json!({ "type": "user", "uuid": id, "timestamp": at,
                "message": { "content": "corrige" } })),
            Call::Edit(path) => {
                let file = format!("{CWD}/{path}");
                line(used("Edit", json!({ "file_path": file })));
                let hunk = json!({ "oldStart": 1, "oldLines": 1, "newStart": 1, "newLines": 1,
                    "lines": ["-a", "+b"] });
                let details = json!({ "filePath": file, "structuredPatch": [hunk] });
                line(result("ok".to_owned(), false, details));
            }
            Call::Run(command, end, output) => {
                let background = *end == End::Background;
                line(used("Bash", json!({ "command": command, "run_in_background": background })));
                let shell = json!({ "stdout": output, "stderr": "", "interrupted": false });
                match *end {
                    End::Code(0) => line(result((*output).to_owned(), false, shell)),
                    End::Code(code) => {
                        let text = format!("Exit code {code}\n{output}");
                        line(result(text.clone(), true, json!(format!("Error: {text}"))));
                    }
                    End::Interrupted => line(result(
                        (*output).to_owned(),
                        false,
                        json!({ "stdout": output, "interrupted": true }),
                    )),
                    End::Background => line(result(
                        "Command running in background with ID: b1.".to_owned(),
                        false,
                        json!({ "stdout": "", "backgroundTaskId": "b1" }),
                    )),
                }
            }
        }
    }
    items(&thread)
}

fn codex_items(calls: &[Call]) -> Vec<ChatItem> {
    let mut messages = Vec::new();
    for (index, call) in calls.iter().enumerate() {
        let (at, id) = (when(index), format!("c{index}"));
        let item = match call {
            Call::Ask => json!({ "type": "userMessage", "id": id,
                "content": [{ "type": "text", "text": "corrige" }] }),
            Call::Edit(path) => json!({ "type": "fileChange", "id": id, "status": "completed",
                "changes": [{ "path": format!("{CWD}/{path}"), "kind": { "type": "update" },
                    "diff": "@@ -1 +1 @@\n-a\n+b\n" }] }),
            Call::Run(command, end, output) => {
                let (status, code) = match *end {
                    End::Code(0) => ("completed", Some(0)),
                    End::Code(code) => ("failed", Some(code)),
                    End::Interrupted => ("failed", Some(-1)),
                    // Encore en cours à la fin du tour.
                    End::Background => ("inProgress", None),
                };
                let quoted = command.replace('\'', "'\\''");
                json!({ "type": "commandExecution", "id": id, "status": status,
                    "command": format!("/bin/bash -lc '{quoted}'"), "cwd": CWD,
                    "exitCode": code, "aggregatedOutput": output,
                    "commandActions": [{ "type": "unknown" }] })
            }
        };
        let params = json!({ "threadId": "t", "turnId": "u", "startedAtMs": at, "item": item });
        messages.push(json!({ "method": "item/started", "params": params }));
        if !matches!(call, Call::Run(_, End::Background, _)) {
            messages.push(json!({ "method": "item/completed", "params":
                { "threadId": "t", "turnId": "u", "item": item } }));
        }
    }
    items(&codex::replay(Path::new(CWD), &messages))
}

fn vibe(calls: &[Call]) -> Vec<ChatItem> {
    let mut lines = Vec::new();
    for (index, call) in calls.iter().enumerate() {
        let (at, id) = (when(index), format!("c{index}"));
        let entry = match call {
            Call::Ask => json!({ "id": id, "type": "message", "role": "user", "createdAt": at,
                "content": [{ "type": "text", "text": "corrige" }] }),
            Call::Edit(path) => json!({ "id": id, "type": "effect", "createdAt": at,
                "detail": { "toolName": "file_system.search_replace",
                    "input": { "file_path": format!("{CWD}/{path}") } },
                "state": { "status": "completed" } }),
            Call::Run(command, end, output) => {
                let background = *end == End::Background;
                let state = match *end {
                    End::Interrupted => json!({ "status": "cancelled", "outputText": output }),
                    // **Constaté** : un code non nul reste « completed ».
                    End::Code(code) => json!({ "status": "completed", "output": {
                        "structured_content": { "command": command, "returncode": code,
                            "stdout": output, "stderr": "", "timed_out": false,
                            "was_truncated": false } } }),
                    End::Background => json!({ "status": "completed", "output": {
                        "structured_content": { "command": command, "status": "running",
                            "exit_code": null, "returncode": 0, "background": true,
                            "session_id": "s1", "output": "" } } }),
                };
                json!({ "id": id, "type": "effect", "createdAt": at, "detail": {
                    "toolName": "file_system.bash",
                    "input": { "command": command, "background": background } },
                    "state": state })
            }
        };
        lines.push(json!({ "type": "projection_delta",
            "payload": { "delta": [{ "op": "append_entry", "entry": entry }] } }));
    }
    let folder = tempfile::tempdir().unwrap();
    write_lines(&folder.path().join("journal/1.jsonl"), &lines);
    let mut thread = Thread::default();
    Reader::Vibe(Vibe::new(folder.path().into())).read(&mut thread, Path::new(CWD));
    items(&thread)
}

fn write_lines(path: &Path, lines: &[Value]) {
    std::fs::create_dir_all(path.parent().unwrap()).unwrap();
    let text: Vec<String> = lines.iter().map(Value::to_string).collect();
    std::fs::write(path, text.join("\n") + "\n").unwrap();
}

/// La forme de Gemini vient de sa source (0.74.1) : à prouver sur un vrai journal.
fn gemini(calls: &[Call]) -> Vec<ChatItem> {
    let mut lines = vec![json!({ "sessionId": "s", "kind": "main" })];
    for (index, call) in calls.iter().enumerate() {
        let (at, id) = (iso(when(index)), format!("c{index}"));
        let answered = |name: &str, args: Value, status: &str, said: String, shown: &str| {
            json!({ "id": id, "type": "gemini", "timestamp": at, "content": "", "toolCalls": [{
                "id": "call", "name": name, "args": args, "status": status,
                "result": [{ "functionResponse": { "response": { "output": said } } }],
                "resultDisplay": shown }] })
        };
        lines.push(match call {
            Call::Ask => {
                json!({ "id": id, "type": "user", "timestamp": at, "content": "corrige" })
            }
            Call::Edit(path) => answered(
                "replace",
                json!({ "file_path": format!("{CWD}/{path}") }),
                "success",
                String::new(),
                "",
            ),
            Call::Run(command, end, output) => {
                let background = *end == End::Background;
                let args = json!({ "command": command, "is_background": background });
                let exit = match *end {
                    End::Code(0) => String::new(),
                    End::Code(code) => format!("\nExit Code: {code}"),
                    _ => String::new(),
                };
                let (status, said) = match *end {
                    End::Code(_) => {
                        ("success", format!("Output: {output}{exit}\nProcess Group PGID: 7"))
                    }
                    End::Interrupted => ("cancelled", "Command was cancelled by user.".to_owned()),
                    End::Background => {
                        ("success", "Command moved to background (PID: 7).".to_owned())
                    }
                };
                answered("run_shell_command", args, status, said, output)
            }
        });
    }
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("s.jsonl");
    write_lines(&path, &lines);
    let mut thread = Thread::default();
    Reader::Gemini(Gemini::new(path)).read(&mut thread, Path::new(CWD));
    items(&thread)
}

fn thread(tool: Tool, calls: &[Call]) -> Vec<ChatItem> {
    match tool {
        Tool::Claude => claude(calls),
        Tool::Codex => codex_items(calls),
        Tool::Vibe => vibe(calls),
        Tool::Gemini => gemini(calls),
    }
}

fn here() -> Project {
    Project {
        cwd: CWD.into(),
        roots: vec![CWD.into()],
        code_at_ms: Some(EDIT_MS),
        ..Project::default()
    }
}

fn after_edit(calls: Vec<Call>) -> Vec<Call> {
    [vec![Call::Ask, Call::Edit("src/a.ts")], calls].concat()
}

fn proof(proofs: &Proofs, kind: ProofKind) -> &Proof {
    proofs.items.iter().find(|p| p.kind == kind).unwrap_or_else(|| panic!("{kind:?}: {proofs:?}"))
}

#[track_caller]
fn expect(name: &str, calls: Vec<Call>, state: ProofState) {
    let calls = after_edit(calls);
    for tool in TOOLS {
        let proofs = assemble(&thread(tool, &calls), &here());
        assert_eq!(proof(&proofs, ProofKind::Tests).state, state, "{name} / {tool:?}: {proofs:?}");
    }
}

const GOOD: &str = "# tests 3\n# pass 3\n# fail 0";
const BAD: &str = "# tests 3\n# pass 2\n# fail 1";

#[test]
fn a_check_that_exits_zero_is_passed_and_a_nonzero_one_is_failed_for_every_tool() {
    expect("success", vec![run("npm test", End::Code(0), GOOD)], Passed);
    expect("failure", vec![run("npm test", End::Code(1), BAD)], Failed);
    expect("silent failure", vec![run("npm test", End::Code(1), "boom")], Failed);
    expect("zero failed but code 1", vec![run("cargo test", End::Code(101), "0 failed")], Failed);
    expect("timeout", vec![run("timeout 60 npm test", End::Code(124), "")], Unconfirmed);
}

#[test]
fn a_filtered_output_never_passes_but_a_visible_failure_fails_for_every_tool() {
    expect("tail", vec![run("npm test 2>&1 | tail -5", End::Code(0), GOOD)], Unconfirmed);
    expect("grep", vec![run("npm test | grep pass", End::Code(0), GOOD)], Unconfirmed);
    expect("tail, failure read", vec![run("cargo test | tail", End::Code(0), BAD)], Failed);
    expect(
        "pipefail",
        vec![run("set -o pipefail; npm test | tail -5", End::Code(0), GOOD)],
        Passed,
    );
}

#[test]
fn what_decides_the_code_after_the_check_leaves_it_unconfirmed_for_every_tool() {
    for command in ["npm test || true", "npm test; echo fini", "npm test &", "npm test\nls"] {
        expect(command, vec![run(command, End::Code(0), "fini")], Unconfirmed);
    }
    // Codex suit le processus jusqu'à sa fin ; les autres ne la lisent jamais.
    let detached = after_edit(vec![run("npm test", End::Background, "")]);
    for tool in TOOLS {
        let proofs = assemble(&thread(tool, &detached), &here());
        let expected = if tool == Tool::Codex { Running } else { Unconfirmed };
        assert_eq!(proof(&proofs, ProofKind::Tests).state, expected, "{tool:?}");
    }
    expect("interrupted", vec![run("npm test", End::Interrupted, GOOD)], Unconfirmed);
}

#[test]
fn code_zero_with_announced_failures_or_no_test_is_not_a_pass_for_every_tool() {
    expect(
        "result failed",
        vec![run("cargo test", End::Code(0), "test result: FAILED. 1 passed; 1 failed;")],
        Failed,
    );
    for output in [
        "# tests 0\n# pass 0\n# fail 0",
        "No test files found",
        "running 0 tests\n\ntest result: ok. 0 passed; 0 failed; 0 ignored; 0 measured; 9 filtered out",
    ] {
        expect("zero", vec![run("npm test", End::Code(0), output)], Unconfirmed);
    }
}

#[test]
fn a_failing_package_of_a_workspace_is_never_hidden_by_another_for_every_tool() {
    expect("workspaces", vec![run("npm test --workspaces", End::Code(1), BAD)], Failed);
    let one = run("cd a && npm test", End::Code(1), BAD);
    let other = run("cd /work/app/b && npm test", End::Code(0), GOOD);
    expect("two calls", vec![one, other], Failed);
    let filtered =
        run("cargo test -p a", End::Code(101), "test result: FAILED. 0 passed; 1 failed;");
    let passing = run("cargo test -p b", End::Code(0), "test result: ok. 2 passed; 0 failed;");
    expect("two filters", vec![filtered, passing], Failed);
}

#[test]
fn another_runner_never_answers_for_a_failed_one() {
    let cargo = run("cargo test", End::Code(101), "test result: FAILED. 0 passed; 1 failed;");
    let npm = run("npm test", End::Code(0), GOOD);
    expect("two runners", vec![cargo.clone(), npm.clone()], Failed);
    // Après une modification, seul `npm test` relancé : l'autre reste à refaire.
    expect("one rerun", vec![cargo, Call::Edit("src/a.ts"), npm], Stale);
    let unknown = run("cd $A && npm test", End::Code(1), BAD);
    let other = run("cd $B && npm test", End::Code(0), GOOD);
    expect("unknown folders", vec![unknown, other], Failed);
}

#[test]
fn one_of_two_declared_suites_is_only_a_part() {
    let both = Project { offers: vec![ProofKind::Tests, ProofKind::Tests], ..here() };
    let one = after_edit(vec![run("npm test", End::Code(0), GOOD)]);
    let proofs = assemble(&claude(&one), &both);
    assert!(proof(&proofs, ProofKind::Tests).partial, "{proofs:?}");
    let two = [one, vec![run("cargo test", End::Code(0), "test result: ok. 1 passed; 0 failed;")]];
    let proofs = assemble(&claude(&two.concat()), &both);
    let tests = proof(&proofs, ProofKind::Tests);
    assert_eq!((tests.state, tests.partial), (Passed, false));
}

#[test]
fn a_rerun_that_passes_replaces_the_failure_for_every_tool() {
    let failing = run("npm test", End::Code(1), BAD);
    expect("rerun", vec![failing.clone(), run("npm test", End::Code(0), GOOD)], Passed);
    // Après correction, un seul fichier relancé : réussi, mais en partie.
    let calls = after_edit(vec![
        failing,
        Call::Edit("src/a.ts"),
        run("npm test -- src/a.test.ts", End::Code(0), GOOD),
    ]);
    for tool in TOOLS {
        let proofs = assemble(&thread(tool, &calls), &here());
        let tests = proof(&proofs, ProofKind::Tests);
        assert_eq!((tests.state, tests.partial), (Passed, true), "{tool:?}");
    }
}

#[test]
fn a_modification_after_the_check_makes_it_stale_even_a_failed_one_for_every_tool() {
    for (end, output) in [(End::Code(0), GOOD), (End::Code(1), BAD)] {
        expect("edit after", vec![run("npm test", end, output), Call::Edit("src/b.ts")], Stale);
    }
    // La documentation ne compte pas.
    expect("docs", vec![run("npm test", End::Code(0), GOOD), Call::Edit("README.md")], Passed);
}

#[test]
fn a_file_changed_during_or_after_the_check_makes_it_stale() {
    let calls = after_edit(vec![run("npm test", End::Code(0), GOOD)]);
    for tool in TOOLS {
        let items = thread(tool, &calls);
        for (changed, state) in [(when(2) + 1_000, Passed), (when(2) + 5_000, Stale)] {
            let project = Project { code_at_ms: Some(changed), ..here() };
            let proofs = assemble(&items, &project);
            assert_eq!(proof(&proofs, ProofKind::Tests).state, state, "{tool:?}");
        }
        let unknown = Project { code_at_ms: None, ..here() };
        let proofs = assemble(&items, &unknown);
        assert_eq!(proof(&proofs, ProofKind::Tests).state, Unconfirmed, "{tool:?}");
    }
}

#[test]
fn nothing_is_shown_without_a_change_and_missing_checks_are_named() {
    let offers = vec![ProofKind::Tests, ProofKind::Lint];
    let project = Project { offers, ..here() };
    for tool in TOOLS {
        let asked = [Call::Ask, run("npm test", End::Code(0), GOOD)];
        assert_eq!(assemble(&thread(tool, &asked), &project), Proofs::default(), "{tool:?}");
        let docs = [Call::Ask, Call::Edit("docs/a.md")];
        assert_eq!(assemble(&thread(tool, &docs), &project), Proofs::default(), "{tool:?}");
        let proofs = assemble(&thread(tool, &after_edit(Vec::new())), &project);
        let states: Vec<_> = proofs.items.iter().map(|p| (p.kind, p.state)).collect();
        assert_eq!(states, [(ProofKind::Tests, NotRun), (ProofKind::Lint, NotRun)], "{tool:?}");
    }
}

#[test]
fn only_the_work_since_the_last_request_that_changed_code_counts() {
    let calls = [
        Call::Ask,
        Call::Edit("src/a.ts"),
        run("npm run lint", End::Code(0), ""),
        Call::Ask,
        Call::Edit("src/b.ts"),
        run("npm test", End::Code(0), GOOD),
        Call::Ask,
    ];
    let proofs = assemble(&thread(Tool::Claude, &calls), &here());
    assert_eq!(proofs.items.len(), 1, "{proofs:?}");
    let tests = proof(&proofs, ProofKind::Tests);
    assert_eq!(
        (tests.passed, tests.failed, tests.label.as_deref()),
        (Some(3), Some(0), Some("npm test"))
    );
}

#[test]
fn a_check_from_before_the_request_that_changed_code_is_stale_not_missing() {
    let calls = [
        Call::Ask,
        Call::Edit("src/a.ts"),
        run("npm test", End::Code(0), GOOD),
        Call::Ask,
        Call::Edit("src/b.ts"),
        Call::Ask,
    ];
    let project = Project { offers: vec![ProofKind::Tests, ProofKind::Lint], ..here() };
    for tool in TOOLS {
        let proofs = assemble(&thread(tool, &calls), &project);
        let tests = proof(&proofs, ProofKind::Tests);
        assert_eq!((tests.state, tests.label.as_deref()), (Stale, Some("npm test")), "{tool:?}");
        assert_eq!(tests.passed, None, "{tool:?}");
        assert_eq!(proof(&proofs, ProofKind::Lint).state, NotRun, "{tool:?}");
    }
}

#[test]
fn the_end_of_a_test_output_gives_no_count_but_still_tells_a_failure() {
    let cut = "ℹ skipped 0\nℹ todo 0\nℹ duration_ms 63";
    assert_eq!(super::output::counts(cut), None);
    assert!(super::output::nothing_ran(cut));
    assert!(super::output::failure(ProofKind::Tests, "ℹ fail 1\nℹ skipped 0"));
    let whole = super::output::counts("ℹ pass 2\nℹ fail 0\nℹ skipped 0").unwrap();
    assert_eq!((whole.passed, whole.failed), (2, 0));
}

#[test]
fn a_check_read_inside_a_shell_does_not_cast_doubt_on_the_others() {
    use super::shell::suspect;
    assert_eq!(suspect("via-merja bash -c 'npm test | tail -3'"), None);
    assert_eq!(suspect("bash -c './scripts/test.sh'").as_deref(), Some("./scripts/test.sh"));
    assert_eq!(suspect("bash scripts/test.sh").as_deref(), Some("bash scripts/test.sh"));
}

#[test]
fn a_shell_modification_without_an_edit_tool_counts_once_the_files_say_so() {
    let calls = [
        Call::Ask,
        run("npm test", End::Code(0), GOOD),
        run("sed -i s/a/b/ src/a.ts", End::Code(0), ""),
    ];
    for tool in TOOLS {
        let items = thread(tool, &calls);
        let changed = Project { code_at_ms: Some(when(2) + 10), ..here() };
        let proofs = assemble(&items, &changed);
        assert_eq!(proof(&proofs, ProofKind::Tests).state, Stale, "{tool:?}");
        // Les fichiers n'ont pas bougé depuis : rien n'a été modifié.
        let untouched = Project { code_at_ms: Some(when(0) - 60_000), ..here() };
        assert_eq!(assemble(&items, &untouched), Proofs::default(), "{tool:?}");
    }
}

#[test]
fn the_request_names_what_is_not_proven_and_nothing_else() {
    let project = Project { offers: vec![ProofKind::Types], ..here() };
    let calls = after_edit(vec![
        run("npm test | tail", End::Code(0), GOOD),
        run("npm run lint", End::Code(1), "boom"),
        run("npm run build", End::Code(0), ""),
    ]);
    let text = request(&assemble(&claude(&calls), &project)).unwrap();
    assert!(text.ends_with("tests (`npm test`), types."), "{text}");
    let passed = after_edit(vec![run("npm test", End::Code(0), GOOD)]);
    assert_eq!(request(&assemble(&claude(&passed), &here())), None);
}

/// Genre, succès prouvé, échec attribuable.
fn read(line: &str) -> Vec<(ProofKind, bool, bool)> {
    let found = checks(line, Some(Path::new(CWD)), None);
    found.into_iter().map(|c| (c.kind, c.ok, c.ko)).collect()
}

#[test]
fn the_exit_code_is_only_trusted_when_it_belongs_to_the_check() {
    use ProofKind::Tests;
    for line in [
        "npm test",
        "cd app && npm test",
        "npm test && echo ok",
        "(cd x && npm test) && echo ok",
        "CI=1 timeout 60 npm test",
        "xvfb-run -a npm test",
        "npm test > out.log 2>&1",
        "npm test &> out.log",
        "bash -c \"npm test\"",
        "bash -lc 'cd x && npm test'",
        "npm ci; npm test",
        "ls || true\nnpm test",
        "via-merja npm test",
        "via-merja \"npm test\"",
        "set -euo pipefail\nnpm test | tee out.log",
        "npm test # puis le reste || true",
        "cat <<'FIN' > notes\n|| true\nFIN\nnpm test",
    ] {
        let found = read(line);
        assert!(matches!(found[..], [(Tests, true, _)]), "{line}: {found:?}");
    }
    for line in [
        "npm test || true",
        "npm test; echo fini",
        "npm test &",
        "(npm test) || echo non",
        "(npm test; echo) && echo ok",
        "true || npm test",
        "true || (cd x && npm test)",
        "! npm test",
        "npm test | tail -20",
        "npm test |& tee out.log",
        "if false; then npm test; fi",
        "for p in a b; do npm test; done",
        "exit 0; npm test",
        "trap 'exit 0' EXIT; npm test",
        "f() { npm test; }",
        "(set -o pipefail); npm test | tail",
        "set -o pipefail; set +o pipefail; npm test | tail",
        "bash -c 'npm test; true'",
        "bash -c 'npm test' | tail",
        "npm test && sleep 1 &",
        "ruff check --exit-zero",
    ] {
        let found = read(line);
        assert!(found.iter().all(|(_, ok, _)| !ok), "{line}: {found:?}");
    }
}

#[test]
fn what_only_mentions_a_check_or_never_ends_is_not_one() {
    for line in [
        "echo \"npm test\"",
        "echo npm test",
        "git commit -m \"npm test\"",
        "git commit -m \"$(cat <<'EOF'\nfix (tests)\n\nnpm test\nEOF\n)\"",
        "cat > run.sh <<'EOF'\nnpm test\nEOF",
        "ls # npm test",
        "grep -rn 'cargo test' .",
        "npm run test:watch",
        "npx vitest watch",
        "tsc --watch",
        "npm test --if-present",
        "cargo test --no-run",
        "pytest --collect-only",
        "npm install",
        "make deploy",
        "./check.sh",
        "npm run check",
        "via-merja --later npm test",
        "cargo fmt --check",
        "echo $(npm test)",
        "bash -nc 'npm test'",
    ] {
        assert_eq!(read(line), [], "{line}");
    }
}

#[test]
fn a_failure_code_is_only_blamed_on_the_one_check_that_surely_ran() {
    use ProofKind::{Lint, Tests};
    assert_eq!(read("cd x && npm test"), [(Tests, true, true)]);
    assert_eq!(read("npm ci && npm test"), [(Tests, true, false)]);
    assert_eq!(read("npm test && ./deploy.sh"), [(Tests, true, false)]);
    assert_eq!(read("npm run lint && npm test"), [(Lint, true, false), (Tests, true, false)]);
    assert_eq!(read("npm run lint; npm test"), [(Lint, false, false), (Tests, true, true)]);
    let calls = after_edit(vec![run(
        "cd nowhere && npm test",
        End::Code(1),
        "cd: nowhere: No such file or directory",
    )]);
    let proofs = assemble(&claude(&calls), &here());
    assert_eq!(proof(&proofs, ProofKind::Tests).state, Unconfirmed);
}

#[test]
fn a_part_of_the_tests_is_said() {
    let partial = |line: &str| checks(line, None, None)[0].partial;
    for line in [
        "npm test -- src/a.test.ts",
        "npm test -- panier",
        "npm run test:unit",
        "npm test -w api",
        "pnpm --filter web test",
        "cargo test panier",
        "cargo test -p api",
        "cargo test -- --skip lent",
        "pytest tests/test_a.py",
        "pytest -k panier",
        "npx vitest run -t total",
        "node --test a.test.mjs",
        "go test",
        "eslint src/a.ts",
    ] {
        assert!(partial(line), "{line}");
    }
    for line in [
        "npm test",
        "npm test -- --reporter dot",
        "cargo test --workspace --locked",
        "cargo clippy --workspace --all-targets -- -D warnings",
        "pytest -q",
        "npx vitest run",
        "go test ./...",
        "eslint .",
        "tsc --noEmit -p tsconfig.json",
    ] {
        assert!(!partial(line), "{line}");
    }
}

#[test]
fn the_code_echoed_right_after_or_announced_by_the_launcher_is_the_proof() {
    let echo = "npm test > out.log 2>&1; echo \"code=$?\"";
    expect("echo 0", vec![run(echo, End::Code(0), "code=0")], Passed);
    expect("echo 1", vec![run(echo, End::Code(0), "code=1")], Failed);
    expect("echo lost", vec![run(echo, End::Code(0), "coupé")], Unconfirmed);
    let long = "via-merja npm test | head -3";
    expect("header 0", vec![run(long, End::Code(0), "[merja] code 0, 3 s, 900 lignes")], Passed);
    expect("header 1", vec![run(long, End::Code(0), "[merja] code 1, 3 s, 900 lignes")], Failed);
}

#[test]
fn a_write_in_the_same_line_after_the_check_is_not_a_pass() {
    expect(
        "sed after",
        vec![run("npm test && sed -i s/a/b/ src/a.ts", End::Code(0), GOOD)],
        Unconfirmed,
    );
}

#[test]
fn a_command_cut_in_the_thread_is_not_a_pass() {
    let long = format!("npm test && echo {} || true", "x".repeat(9_000));
    expect("cut", vec![run(&long, End::Code(0), GOOD)], Unconfirmed);
}

fn git(dir: &Path, args: &[&str]) {
    let done = Command::new("git").arg("-C").arg(dir).args(args).output().unwrap();
    assert!(done.status.success(), "{args:?}");
}

#[tokio::test]
async fn the_repository_dates_its_code_and_says_what_it_can_run() {
    let repo = tempfile::tempdir().unwrap();
    let dir = repo.path();
    git(dir, &["init", "-q"]);
    let put = |name: &str, body: &str, at: u64| {
        let path = dir.join(name);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, body).unwrap();
        let time = std::time::UNIX_EPOCH + std::time::Duration::from_secs(at);
        std::fs::File::options().write(true).open(path).unwrap().set_modified(time).unwrap();
    };
    let scripts = r#"{"scripts":{"test":"node --test","lint":"eslint .","start":"node ."}}"#;
    put("package.json", scripts, 100);
    put(".gitignore", "dist/\n", 100);
    put("src/a.js", "1", 200);
    put("README.md", "doc", 900);
    put("dist/out.js", "1", 900);
    let read = project(dir, Some(dir), None).await;
    assert_eq!(read.code_at_ms, Some(200_000));
    assert_eq!(read.offers.len(), 2);
    assert!([ProofKind::Lint, ProofKind::Tests].iter().all(|kind| read.offers.contains(kind)));
    // Un fichier suivi qui disparaît est daté par son dossier.
    git(dir, &["add", "-A"]);
    std::fs::remove_file(dir.join("src/a.js")).unwrap();
    assert!(project(dir, Some(dir), None).await.code_at_ms.unwrap() > 1_000_000);
    let elsewhere = tempfile::tempdir().unwrap();
    assert_eq!(project(elsewhere.path(), None, None).await.code_at_ms, None::<i64>);
    let _: PathBuf = read.cwd;
}

#[test]
fn a_check_of_another_repository_says_nothing_of_this_one_for_every_tool() {
    let project = Project { offers: vec![ProofKind::Tests], ..here() };
    for line in ["cd /work/other && npm test", "npm --prefix /work/other test"] {
        for tool in TOOLS {
            let calls = after_edit(vec![run(line, End::Code(0), GOOD)]);
            let proofs = assemble(&thread(tool, &calls), &project);
            assert_eq!(proof(&proofs, ProofKind::Tests).state, NotRun, "{tool:?} {line}");
        }
    }
    // On ne sait pas où elle a tourné.
    expect("variable", vec![run("cd \"$DIR\" && npm test", End::Code(0), GOOD)], Unconfirmed);
    let lost = "bash: cd: web: No such file or directory\n# pass 3\n# fail 0";
    expect("missing folder", vec![run("cd web; npm test", End::Code(0), lost)], Unconfirmed);
}

#[test]
fn a_shell_modification_right_after_a_quick_check_makes_it_stale() {
    let calls = after_edit(vec![
        run("npm test", End::Code(0), GOOD),
        run("sed -i s/a/b/ src/a.ts", End::Code(0), ""),
    ]);
    for tool in TOOLS {
        let mut items = thread(tool, &calls);
        // Moins que l'écart toléré entre les deux.
        let count = items.len();
        items[count - 1].at_ms = Some(when(2) + 900);
        let project = Project { code_at_ms: Some(when(2) + 950), ..here() };
        let proofs = assemble(&items, &project);
        assert_eq!(proof(&proofs, ProofKind::Tests).state, Stale, "{tool:?}");
    }
}

#[test]
fn a_launcher_we_cannot_read_leaves_the_doubt_instead_of_not_run() {
    let project = Project { offers: vec![ProofKind::Tests], ..here() };
    let state = |line: &str| {
        let items = claude(&after_edit(vec![run(line, End::Code(0), "ok")]));
        let proofs = assemble(&items, &project);
        let tests = proof(&proofs, ProofKind::Tests).clone();
        assert_eq!(request(&proofs).is_some(), tests.state != Passed, "{line}");
        (tests.state, tests.label)
    };
    for line in
        ["devcheck --quick", "./scripts/test-kit.sh", "bash scripts/ci.sh", "npm run verify"]
    {
        assert_eq!(state(line), (Unconfirmed, Some(line.to_owned())), "{line}");
    }
    assert_eq!(state("docker compose run --rm web npm test").0, Unconfirmed);
    for line in ["npm ci", "test -f package.json", "cat test.js", "git status", "grep test a.ts"] {
        assert_eq!(state(line), (NotRun, None), "{line}");
    }
    // Le script inconnu n'est pas redemandé : c'est le contrôle qui l'est.
    let items = claude(&after_edit(vec![run("devcheck", End::Code(0), "ok")]));
    assert!(request(&assemble(&items, &project)).unwrap().ends_with(": tests."));
}

#[test]
fn a_make_target_is_a_check_unless_it_had_nothing_to_do() {
    expect("make", vec![run("make test", End::Code(0), "ok")], Passed);
    expect("make failed", vec![run("make test", End::Code(2), "boom")], Failed);
    let idle = "make: Nothing to be done for 'test'.";
    expect("nothing", vec![run("make test", End::Code(0), idle)], Unconfirmed);
    let fresh = "make: 'test' is up to date.";
    expect("up to date", vec![run("make test", End::Code(0), fresh)], Unconfirmed);
    assert!(checks("make -i test", None, None).is_empty());
    assert!(checks("make lint test", None, None).is_empty());
}

#[tokio::test]
async fn the_worktree_the_tool_changed_is_the_one_that_counts() {
    let place = tempfile::tempdir().unwrap();
    // Un dossier de Claude Code sur le chemin ne fait pas de son contenu un réglage.
    let (main, tree) = (place.path().join("main"), place.path().join("main/.claude/worktrees/b"));
    for dir in [&main, &tree] {
        std::fs::create_dir_all(dir.join("src")).unwrap();
        git(dir, &["init", "-q"]);
        std::fs::write(dir.join("src/a.ts"), "1").unwrap();
        std::fs::write(dir.join("package.json"), r#"{"scripts":{"test":"node --test"}}"#).unwrap();
    }
    let real = std::fs::canonicalize(&tree).unwrap();
    let edited = tree.join("src/a.ts").display().to_string();
    let calls = after_edit(vec![run("npm test", End::Code(0), GOOD)]);
    let mut items = claude(&calls);
    for item in &mut items {
        let now = i64::try_from(
            std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_millis(),
        );
        item.at_ms = Some(now.unwrap() + 10_000);
        let super::ChatContent::Tool(tool) = &mut item.content else { continue };
        tool.cwd = Some(tree.display().to_string());
        if tool.action == super::ToolAction::Edit {
            tool.subject = Some(edited.clone());
            tool.files.clear();
        }
    }
    let repos = super::repositories(&items, &main);
    assert_eq!(repos, [real]);
    let project = project(&main, Some(&repos[0]), None).await;
    let proofs = assemble(&items, &project);
    assert_eq!(proof(&proofs, ProofKind::Tests).state, Passed, "{proofs:?}");
    // Les mêmes tests, lancés dans le dépôt principal, ne prouvent rien du worktree.
    for item in &mut items {
        let super::ChatContent::Tool(tool) = &mut item.content else { continue };
        tool.cwd = Some(main.display().to_string());
    }
    let proofs = assemble(&items, &project);
    assert_eq!(proof(&proofs, ProofKind::Tests).state, NotRun, "{proofs:?}");
}

/// Une demande déjà en file n'est pas redoublée parce qu'une app d'une autre langue la redemande.
#[test]
fn a_request_waiting_in_another_language_is_the_same() {
    let waiting = RUN.fr.replace("{}", "tests, lint");
    assert!(same_request(&waiting, &RUN.en.replace("{}", "tests, lint")));
    assert!(!same_request(&waiting, &RUN.en.replace("{}", "tests")));
    assert!(!same_request("Ajoute un essai", &waiting));
}
