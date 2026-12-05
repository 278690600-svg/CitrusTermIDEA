mod protocol;

use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;
use std::process::Command;
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use anyhow::{Context, Result};
use notify::{Config, RecommendedWatcher, RecursiveMode, Watcher};
pub use protocol::{KernelRequest, KernelResponse};
use serde_json::{json, Value};
use walkdir::WalkDir;

const DEFAULT_IGNORED_DIRS: &[&str] = &[
    ".git",
    ".hg",
    ".svn",
    ".build",
    ".cache",
    "node_modules",
    "out",
    "out-vscode-min",
    "out-vscode-reh-min",
    "out-vscode-reh-web-min",
    "out-build",
    "out-editor",
    "out-editor-src",
    "out-monaco-editor-core",
    "dist",
    "target",
    "__pycache__",
    ".next",
    "VSCode-win32-x64",
    "VSCode-win32-arm64",
];

const MAX_SEARCH_FILE_BYTES: u64 = 2_000_000;

#[derive(Default)]
pub struct KernelService {
    state: KernelState,
}

#[derive(Default)]
struct KernelState {
    entries: BTreeMap<String, Value>,
    workspaces: BTreeMap<String, WorkspaceRuntime>,
}

#[derive(Default)]
struct WorkspaceRuntime {
    cached_index: Option<Value>,
    cached_files: Vec<CachedFileEntry>,
    last_indexed_at: Option<u64>,
    watch: Option<WorkspaceWatchHandle>,
}

#[derive(Clone)]
struct CachedFileEntry {
    relative_path: String,
    absolute_path: String,
    bytes: u64,
    extension: String,
}

struct WorkspaceWatchHandle {
    watcher: RecommendedWatcher,
    state: Arc<Mutex<WorkspaceWatchState>>,
}

#[derive(Default)]
struct WorkspaceWatchState {
    dirty: bool,
    event_count: u64,
    last_event_at: Option<u64>,
    last_error: Option<String>,
}

impl KernelService {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn kernel_version(&self) -> &'static str {
        env!("CARGO_PKG_VERSION")
    }

    pub fn handle_json_line(&mut self, line: &str) -> KernelResponse {
        match serde_json::from_str::<KernelRequest>(line) {
            Ok(request) => self.handle_request(request),
            Err(error) => KernelResponse::failure(
                "invalid".to_string(),
                "BAD_REQUEST",
                format!("invalid JSON request: {error}"),
            ),
        }
    }

    pub fn handle_request(&mut self, request: KernelRequest) -> KernelResponse {
        match self.invoke(&request.method, request.params) {
            Ok(result) => KernelResponse::success(request.id, result),
            Err(error) => {
                let code = map_error_code(&request.method);
                KernelResponse::failure(request.id, code, error.to_string())
            }
        }
    }

    pub fn invoke(&mut self, method: &str, params: Value) -> Result<Value> {
        match method {
            "kernel/ping" => Ok(json!({
                "message": params.get("message").and_then(Value::as_str).unwrap_or("pong"),
                "kernelVersion": self.kernel_version()
            })),
            "kernel/capabilities" => Ok(json!({
                "transport": "stdio",
                "capabilities": Self::capabilities()
            })),
            "workspace/snapshot" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                snapshot_workspace(root)
            }
            "workspace/index" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                let index = rebuild_workspace_index(&mut self.state, root)?;
                self.state
                    .entries
                    .insert(format!("workspace:index:{root}"), index.clone());
                Ok(index)
            }
            "workspace/indexCached" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                index_workspace_cached(&mut self.state, root)
            }
            "workspace/context" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                let query = params.get("query").and_then(Value::as_str).unwrap_or_default();
                let max_files = params.get("maxFiles").and_then(Value::as_u64).unwrap_or(8) as usize;
                let max_text_matches = params
                    .get("maxTextMatches")
                    .and_then(Value::as_u64)
                    .unwrap_or(12) as usize;
                prepare_workspace_context(&mut self.state, root, query, max_files, max_text_matches)
            }
            "workspace/listDirectory" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                let path = params.get("path").and_then(Value::as_str).unwrap_or("");
                list_workspace_directory(root, path)
            }
            "project/overview" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                let query = params.get("query").and_then(Value::as_str).unwrap_or_default();
                project_overview(&mut self.state, root, query)
            }
            "workspace/watch/start" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                start_workspace_watch(&mut self.state, root)
            }
            "workspace/watch/status" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                workspace_watch_status(&mut self.state, root)
            }
            "workspace/watch/stop" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                let existed = stop_workspace_watch(&mut self.state, root);
                Ok(json!({
                    "root": root,
                    "stopped": existed
                }))
            }
            "search/files" => {
                let query = params.get("query").and_then(Value::as_str).unwrap_or_default();
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                let max_results = params.get("maxResults").and_then(Value::as_u64).unwrap_or(50) as usize;
                search_workspace_files(&mut self.state, root, query, max_results)
            }
            "search/text" => {
                let query = params.get("query").and_then(Value::as_str).unwrap_or_default();
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                let max_results = params.get("maxResults").and_then(Value::as_u64).unwrap_or(50) as usize;
                search_workspace_text(&mut self.state, root, query, max_results)
            }
            "file/readText" => {
                let path = params.get("path").and_then(Value::as_str).unwrap_or_default();
                read_text_file(path)
            }
            "file/writeText" => {
                let path = params.get("path").and_then(Value::as_str).unwrap_or_default();
                let content = params.get("content").and_then(Value::as_str).unwrap_or_default();
                write_text_file(path, content)
            }
            "git/status" => {
                let root = params.get("root").and_then(Value::as_str).unwrap_or(".");
                git_status(root)
            }
            "state/get" => {
                let key = params.get("key").and_then(Value::as_str).unwrap_or_default();
                let value = self.state.entries.get(key).cloned().unwrap_or(Value::Null);
                Ok(json!({ "key": key, "value": value }))
            }
            "state/put" => {
                let key = params.get("key").and_then(Value::as_str).unwrap_or_default();
                let value = params.get("value").cloned().unwrap_or(Value::Null);
                self.state.entries.insert(key.to_string(), value.clone());
                Ok(json!({ "key": key, "value": value }))
            }
            _ => anyhow::bail!("unknown method: {}", method),
        }
    }

    pub fn capabilities() -> &'static [&'static str] {
        &[
            "kernel/ping",
            "kernel/capabilities",
            "workspace/index",
            "workspace/indexCached",
            "workspace/snapshot",
            "workspace/context",
            "workspace/listDirectory",
            "project/overview",
            "workspace/watch/start",
            "workspace/watch/status",
            "workspace/watch/stop",
            "search/files",
            "search/text",
            "file/readText",
            "file/writeText",
            "git/status",
            "state/get",
            "state/put",
        ]
    }
}

fn map_error_code(method: &str) -> &'static str {
    match method {
        "workspace/snapshot" => "SNAPSHOT_FAILED",
        "workspace/index" => "INDEX_FAILED",
        "workspace/indexCached" => "INDEX_CACHE_FAILED",
        "workspace/context" => "CONTEXT_FAILED",
        "workspace/listDirectory" => "DIRECTORY_LIST_FAILED",
        "project/overview" => "PROJECT_OVERVIEW_FAILED",
        "workspace/watch/start" => "WATCH_START_FAILED",
        "workspace/watch/status" => "WATCH_STATUS_FAILED",
        "search/files" => "FILE_SEARCH_FAILED",
        "search/text" => "SEARCH_FAILED",
        "file/readText" => "FILE_READ_FAILED",
        "file/writeText" => "FILE_WRITE_FAILED",
        "git/status" => "GIT_STATUS_FAILED",
        "state/get" | "state/put" => "STATE_FAILED",
        _ => "METHOD_NOT_FOUND",
    }
}

fn snapshot_workspace(root: &str) -> Result<Value> {
    let root_path = PathBuf::from(root);
    let mut directories = 0_u64;
    let mut files = 0_u64;
    let mut preview = Vec::new();
    let mut ignored_directories = 0_u64;

    if root_path.exists() {
        for entry in std::fs::read_dir(&root_path)? {
            let entry = entry?;
            let path = entry.path();
            let metadata = entry.metadata()?;
            if metadata.is_dir() {
                if should_ignore_path(&path) {
                    ignored_directories += 1;
                    continue;
                }
                directories += 1;
            } else {
                files += 1;
            }
            if preview.len() < 12 {
                preview.push(
                    path.file_name()
                        .and_then(|value| value.to_str())
                        .unwrap_or_default()
                        .to_string(),
                );
            }
        }
    }

    Ok(json!({
        "root": root_path,
        "directories": directories,
        "files": files,
        "ignoredDirectories": ignored_directories,
        "preview": preview
    }))
}

fn build_workspace_inventory(root: &str) -> Result<(Value, Vec<CachedFileEntry>)> {
    let root_path = PathBuf::from(root);
    let mut directories = 0_u64;
    let mut files = 0_u64;
    let mut skipped_directories = 0_u64;
    let mut largest_files = Vec::new();
    let mut extension_counts: BTreeMap<String, u64> = BTreeMap::new();
    let mut file_entries = Vec::new();

    let walker = WalkDir::new(&root_path).into_iter().filter_entry(|entry| {
        let ignored = entry.file_type().is_dir() && should_ignore_path(entry.path());
        if ignored {
            skipped_directories += 1;
        }
        !ignored
    });

    for entry in walker.filter_map(Result::ok) {
        let metadata = entry.metadata()?;
        if metadata.is_dir() {
            directories += 1;
            continue;
        }

        if !metadata.is_file() {
            continue;
        }

        files += 1;
        let relative_path = relative_display_path(&root_path, entry.path());
        let extension = entry
            .path()
            .extension()
            .and_then(|value| value.to_str())
            .map(|value| value.to_ascii_lowercase())
            .unwrap_or_default();

        if !extension.is_empty() {
            *extension_counts.entry(extension.clone()).or_insert(0) += 1;
        }

        largest_files.push((metadata.len(), relative_path.clone()));
        file_entries.push(CachedFileEntry {
            relative_path,
            absolute_path: entry.path().display().to_string(),
            bytes: metadata.len(),
            extension,
        });
    }

    largest_files.sort_by(|left, right| right.0.cmp(&left.0));
    largest_files.truncate(10);

    let mut extension_rows: Vec<(String, u64)> = extension_counts.into_iter().collect();
    extension_rows.sort_by(|left, right| right.1.cmp(&left.1).then_with(|| left.0.cmp(&right.0)));

    let top_extensions: Vec<Value> = extension_rows
        .into_iter()
        .map(|(extension, count)| {
            json!({
                "extension": extension,
                "count": count
            })
        })
        .take(12)
        .collect();

    let largest_files_json: Vec<Value> = largest_files
        .into_iter()
        .map(|(bytes, file)| {
            json!({
                "path": file,
                "bytes": bytes
            })
        })
        .collect();

    Ok((
        json!({
            "root": root_path,
            "directories": directories,
            "files": files,
            "skippedDirectories": skipped_directories,
            "indexedFiles": file_entries.len(),
            "indexedAt": now_unix_timestamp(),
            "topExtensions": top_extensions,
            "largestFiles": largest_files_json
        }),
        file_entries,
    ))
}

fn rebuild_workspace_index(state: &mut KernelState, root: &str) -> Result<Value> {
    let (index, files) = build_workspace_inventory(root)?;
    let runtime = state.workspaces.entry(root.to_string()).or_default();
    runtime.cached_index = Some(index.clone());
    runtime.cached_files = files;
    runtime.last_indexed_at = Some(now_unix_timestamp());
    mark_watch_clean(runtime);
    Ok(index)
}

fn index_workspace_cached(state: &mut KernelState, root: &str) -> Result<Value> {
    let (index, _, cached) = ensure_workspace_inventory(state, root)?;
    let runtime = state.workspaces.entry(root.to_string()).or_default();
    let watch_status = runtime.watch.as_ref().map(snapshot_watch_state);

    Ok(json!({
        "root": root,
        "cached": cached,
        "index": index,
        "watch": watch_status
    }))
}

fn ensure_workspace_inventory(
    state: &mut KernelState,
    root: &str,
) -> Result<(Value, Vec<CachedFileEntry>, bool)> {
    let needs_rebuild = {
        let runtime = state.workspaces.entry(root.to_string()).or_default();
        runtime.cached_index.is_none() || runtime.cached_files.is_empty() || watch_is_dirty(runtime)
    };

    if needs_rebuild {
        let index = rebuild_workspace_index(state, root)?;
        let runtime = state.workspaces.entry(root.to_string()).or_default();
        return Ok((index, runtime.cached_files.clone(), false));
    }

    let runtime = state.workspaces.entry(root.to_string()).or_default();
    Ok((
        runtime.cached_index.clone().unwrap_or(Value::Null),
        runtime.cached_files.clone(),
        true,
    ))
}

fn search_workspace_files(state: &mut KernelState, root: &str, query: &str, max_results: usize) -> Result<Value> {
    let normalized_query = query.trim().to_ascii_lowercase();
    let (_, files, cached) = ensure_workspace_inventory(state, root)?;
    let mut scored_matches = Vec::new();

    if normalized_query.is_empty() {
        return Ok(json!({
            "query": query,
            "root": root,
            "cachedIndex": cached,
            "results": []
        }));
    }

    for file in &files {
        let relative_path = file.relative_path.to_ascii_lowercase();
        let file_name = PathBuf::from(&file.relative_path)
            .file_name()
            .and_then(|value| value.to_str())
            .map(|value| value.to_ascii_lowercase())
            .unwrap_or_default();

        let score = if file_name == normalized_query {
            Some(400_i32)
        } else if file_name.starts_with(&normalized_query) {
            Some(320_i32)
        } else if file_name.contains(&normalized_query) {
            Some(240_i32)
        } else if relative_path.contains(&normalized_query) {
            Some(160_i32)
        } else {
            None
        };

        if let Some(score) = score {
            scored_matches.push((score, file.relative_path.len(), file.clone()));
        }
    }

    scored_matches.sort_by(|left, right| right.0.cmp(&left.0).then_with(|| left.1.cmp(&right.1)));

    let results: Vec<Value> = scored_matches
        .into_iter()
        .take(max_results)
        .map(|(score, _, file)| {
            json!({
                "path": file.relative_path,
                "absolutePath": file.absolute_path,
                "bytes": file.bytes,
                "extension": file.extension,
                "score": score
            })
        })
        .collect();

    Ok(json!({
        "query": query,
        "root": root,
        "cachedIndex": cached,
        "indexedFiles": files.len(),
        "results": results
    }))
}

fn search_workspace_text(state: &mut KernelState, root: &str, query: &str, max_results: usize) -> Result<Value> {
    let normalized_query = query.trim();
    let (_, files, cached) = ensure_workspace_inventory(state, root)?;
    let mut results = Vec::new();
    let mut scanned_files = 0_u64;

    if normalized_query.is_empty() {
        return Ok(json!({
            "query": query,
            "root": root,
            "cachedIndex": cached,
            "scannedFiles": scanned_files,
            "results": results
        }));
    }

    for file in &files {
        let absolute_path = PathBuf::from(&file.absolute_path);
        if should_skip_search_file(&absolute_path, file.bytes) {
            continue;
        }
        scanned_files += 1;

        let Ok(contents) = std::fs::read_to_string(&absolute_path) else {
            continue;
        };

        for (index, line) in contents.lines().enumerate() {
            if !line.contains(normalized_query) {
                continue;
            }

            results.push(json!({
                "path": file.relative_path,
                "absolutePath": file.absolute_path,
                "line": index + 1,
                "preview": line.trim()
            }));

            if results.len() >= max_results {
                return Ok(json!({
                    "query": query,
                    "root": root,
                    "cachedIndex": cached,
                    "scannedFiles": scanned_files,
                    "results": results,
                    "truncated": true
                }));
            }
        }
    }

    Ok(json!({
        "query": query,
        "root": root,
        "cachedIndex": cached,
        "scannedFiles": scanned_files,
        "results": results,
        "truncated": false
    }))
}

fn prepare_workspace_context(
    state: &mut KernelState,
    root: &str,
    query: &str,
    max_files: usize,
    max_text_matches: usize,
) -> Result<Value> {
    let (index, _, cached) = ensure_workspace_inventory(state, root)?;
    let file_matches = search_workspace_files(state, root, query, max_files)?;
    let text_matches = search_workspace_text(state, root, query, max_text_matches)?;
    let runtime = state.workspaces.entry(root.to_string()).or_default();

    Ok(json!({
        "root": root,
        "query": query,
        "cachedIndex": cached,
        "lastIndexedAt": runtime.last_indexed_at,
        "watch": runtime.watch.as_ref().map(snapshot_watch_state),
        "index": index,
        "fileMatches": file_matches.get("results").cloned().unwrap_or_else(|| json!([])),
        "textMatches": text_matches.get("results").cloned().unwrap_or_else(|| json!([]))
    }))
}

fn project_overview(state: &mut KernelState, root: &str, query: &str) -> Result<Value> {
    let snapshot = snapshot_workspace(root)?;
    let index = index_workspace_cached(state, root)?;
    let git = git_status(root)?;
    let watch = workspace_watch_status(state, root)?;
    let context = if query.trim().is_empty() {
        Value::Null
    } else {
        prepare_workspace_context(state, root, query, 8, 8)?
    };

    Ok(json!({
        "root": root,
        "query": query,
        "snapshot": snapshot,
        "index": index,
        "watch": watch,
        "git": git,
        "context": context
    }))
}

fn list_workspace_directory(root: &str, path: &str) -> Result<Value> {
    let root_path = PathBuf::from(root);
    let target_path = if path.trim().is_empty() {
        root_path.clone()
    } else {
        root_path.join(path)
    };

    let mut entries = Vec::new();
    for entry in fs::read_dir(&target_path)
        .with_context(|| format!("failed to read directory {}", target_path.display()))?
    {
        let entry = entry?;
        let entry_path = entry.path();
        if should_ignore_path(&entry_path) {
            continue;
        }

        let metadata = entry.metadata()?;
        let kind = if metadata.is_dir() { "directory" } else if metadata.is_file() { "file" } else { "other" };
        let relative_path = relative_display_path(&root_path, &entry_path);
        let name = entry_path
            .file_name()
            .and_then(|value| value.to_str())
            .unwrap_or_default()
            .to_string();
        let child_count = if metadata.is_dir() {
            fs::read_dir(&entry_path)
                .ok()
                .map(|iter| {
                    iter.filter_map(|child| child.ok())
                        .filter(|child| !should_ignore_path(&child.path()))
                        .count()
                })
                .unwrap_or(0)
        } else {
            0
        };

        entries.push(json!({
            "name": name,
            "path": relative_path,
            "absolutePath": entry_path.display().to_string(),
            "kind": kind,
            "bytes": if metadata.is_file() { metadata.len() } else { 0 },
            "childCount": child_count
        }));
    }

    entries.sort_by(|left, right| {
        let left_kind = left.get("kind").and_then(Value::as_str).unwrap_or("other");
        let right_kind = right.get("kind").and_then(Value::as_str).unwrap_or("other");
        let left_name = left.get("name").and_then(Value::as_str).unwrap_or_default();
        let right_name = right.get("name").and_then(Value::as_str).unwrap_or_default();
        left_kind
            .cmp(right_kind)
            .then_with(|| left_name.to_ascii_lowercase().cmp(&right_name.to_ascii_lowercase()))
    });

    Ok(json!({
        "root": root,
        "path": path,
        "entries": entries
    }))
}

fn start_workspace_watch(state: &mut KernelState, root: &str) -> Result<Value> {
    let root_path = PathBuf::from(root);
    if !root_path.exists() {
        anyhow::bail!("workspace root does not exist: {}", root_path.display());
    }

    let runtime = state.workspaces.entry(root.to_string()).or_default();
    if runtime.watch.is_none() {
        let watch_state = Arc::new(Mutex::new(WorkspaceWatchState::default()));
        let watch_state_for_callback = Arc::clone(&watch_state);
        let mut watcher = RecommendedWatcher::new(
            move |result: notify::Result<notify::Event>| {
                if let Ok(mut state) = watch_state_for_callback.lock() {
                    match result {
                        Ok(_event) => {
                            state.dirty = true;
                            state.event_count += 1;
                            state.last_event_at = Some(now_unix_timestamp());
                        }
                        Err(error) => {
                            state.last_error = Some(error.to_string());
                            state.last_event_at = Some(now_unix_timestamp());
                        }
                    }
                }
            },
            Config::default(),
        )?;

        watcher.watch(&root_path, RecursiveMode::Recursive)?;
        runtime.watch = Some(WorkspaceWatchHandle {
            watcher,
            state: watch_state,
        });
    }

    workspace_watch_status(state, root)
}

fn workspace_watch_status(state: &mut KernelState, root: &str) -> Result<Value> {
    let runtime = state.workspaces.entry(root.to_string()).or_default();
    let status = runtime.watch.as_ref().map(snapshot_watch_state);

    Ok(json!({
        "root": root,
        "watching": runtime.watch.is_some(),
        "cachedIndex": runtime.cached_index.is_some(),
        "indexedFiles": runtime.cached_files.len(),
        "lastIndexedAt": runtime.last_indexed_at,
        "status": status
    }))
}

fn stop_workspace_watch(state: &mut KernelState, root: &str) -> bool {
    if let Some(runtime) = state.workspaces.get_mut(root) {
        return runtime.watch.take().is_some();
    }

    false
}

fn git_status(root: &str) -> Result<Value> {
    let root_path = PathBuf::from(root);
    let output = Command::new("git")
        .arg("-C")
        .arg(&root_path)
        .arg("status")
        .arg("--short")
        .arg("--branch")
        .output()
        .with_context(|| format!("failed to execute git in {}", root_path.display()))?;

    if !output.status.success() {
        let message = String::from_utf8_lossy(&output.stderr).trim().to_string();
        return Ok(json!({
            "root": root,
            "isGitRepo": false,
            "message": if message.is_empty() { "not a git repository".to_string() } else { message }
        }));
    }

    let stdout = String::from_utf8_lossy(&output.stdout);
    let mut lines = stdout.lines();
    let branch_line = lines.next().unwrap_or_default().trim().to_string();
    let mut staged = 0_u64;
    let mut modified = 0_u64;
    let mut untracked = 0_u64;
    let mut changes = Vec::new();

    for line in lines {
        let trimmed = line.trim_end();
        if trimmed.is_empty() {
            continue;
        }

        let bytes = trimmed.as_bytes();
        let index_state = bytes.first().copied().unwrap_or(b' ');
        let worktree_state = bytes.get(1).copied().unwrap_or(b' ');
        let path = trimmed.get(3..).unwrap_or(trimmed).to_string();

        if trimmed.starts_with("??") {
            untracked += 1;
        } else {
            if index_state != b' ' {
                staged += 1;
            }
            if worktree_state != b' ' {
                modified += 1;
            }
        }

        changes.push(json!({
            "index": (index_state as char).to_string(),
            "worktree": (worktree_state as char).to_string(),
            "path": path
        }));
    }

    let repo_root = Command::new("git")
        .arg("-C")
        .arg(&root_path)
        .arg("rev-parse")
        .arg("--show-toplevel")
        .output()
        .ok()
        .filter(|result| result.status.success())
        .map(|result| String::from_utf8_lossy(&result.stdout).trim().to_string())
        .unwrap_or_else(|| root_path.display().to_string());

    Ok(json!({
        "root": root,
        "repoRoot": repo_root,
        "isGitRepo": true,
        "branch": branch_line.strip_prefix("## ").unwrap_or(&branch_line),
        "staged": staged,
        "modified": modified,
        "untracked": untracked,
        "totalChanges": changes.len(),
        "changes": changes.into_iter().take(30).collect::<Vec<_>>()
    }))
}

fn read_text_file(path: &str) -> Result<Value> {
    let file_path = PathBuf::from(path);
    let metadata = fs::metadata(&file_path)
        .with_context(|| format!("failed to read metadata for {}", file_path.display()))?;

    if !metadata.is_file() {
        anyhow::bail!("not a regular file: {}", file_path.display());
    }

    if should_skip_search_file(&file_path, metadata.len()) {
        anyhow::bail!("file is too large or not suitable for text editing: {}", file_path.display());
    }

    let content = fs::read_to_string(&file_path)
        .with_context(|| format!("failed to read {}", file_path.display()))?;

    Ok(json!({
        "path": file_path.display().to_string(),
        "bytes": metadata.len(),
        "content": content
    }))
}

fn write_text_file(path: &str, content: &str) -> Result<Value> {
    let file_path = PathBuf::from(path);
    if let Some(parent) = file_path.parent() {
        fs::create_dir_all(parent)
            .with_context(|| format!("failed to create parent directory {}", parent.display()))?;
    }

    fs::write(&file_path, content)
        .with_context(|| format!("failed to write {}", file_path.display()))?;

    Ok(json!({
        "path": file_path.display().to_string(),
        "bytes": content.len()
    }))
}

fn snapshot_watch_state(handle: &WorkspaceWatchHandle) -> Value {
    let _keep_alive = &handle.watcher;
    match handle.state.lock() {
        Ok(state) => json!({
            "dirty": state.dirty,
            "eventCount": state.event_count,
            "lastEventAt": state.last_event_at,
            "lastError": state.last_error
        }),
        Err(error) => json!({
            "dirty": true,
            "eventCount": 0,
            "lastEventAt": now_unix_timestamp(),
            "lastError": error.to_string()
        }),
    }
}

fn watch_is_dirty(runtime: &WorkspaceRuntime) -> bool {
    runtime
        .watch
        .as_ref()
        .and_then(|handle| handle.state.lock().ok().map(|state| state.dirty))
        .unwrap_or(false)
}

fn mark_watch_clean(runtime: &WorkspaceRuntime) {
    if let Some(handle) = runtime.watch.as_ref() {
        if let Ok(mut state) = handle.state.lock() {
            state.dirty = false;
            state.last_error = None;
        }
    }
}

fn now_unix_timestamp() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_secs())
        .unwrap_or_default()
}

fn relative_display_path(root: &std::path::Path, path: &std::path::Path) -> String {
    path.strip_prefix(root)
        .unwrap_or(path)
        .display()
        .to_string()
}

fn should_ignore_path(path: &std::path::Path) -> bool {
    path.components().any(|component| {
        let name = component.as_os_str().to_string_lossy();
        DEFAULT_IGNORED_DIRS
            .iter()
            .any(|ignored| name.eq_ignore_ascii_case(ignored))
    })
}

fn should_skip_search_file(path: &std::path::Path, byte_len: u64) -> bool {
    if byte_len > MAX_SEARCH_FILE_BYTES {
        return true;
    }

    let file_name = path
        .file_name()
        .and_then(|value| value.to_str())
        .map(|value| value.to_ascii_lowercase())
        .unwrap_or_default();

    file_name.ends_with(".map") || file_name.ends_with(".min.js") || file_name.ends_with(".min.css")
}
