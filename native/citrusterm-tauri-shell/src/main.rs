#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::path::PathBuf;
use std::sync::Mutex;

use citrusterm_kernel_core::KernelService;
use serde::Serialize;
use serde_json::{json, Value};
use tauri::State;

#[derive(Default)]
struct ShellState {
    kernel: Mutex<KernelService>,
}

#[derive(Serialize)]
struct ShellBootstrap {
    default_workspace: String,
    capabilities: Vec<String>,
    kernel_version: String,
}

#[tauri::command]
fn bootstrap_shell(state: State<'_, ShellState>) -> Result<ShellBootstrap, String> {
    let mut kernel = state.kernel.lock().map_err(|error| error.to_string())?;
    let capabilities = kernel
        .invoke("kernel/capabilities", json!({}))
        .map_err(|error| error.to_string())?;
    let default_workspace = std::env::current_dir()
        .unwrap_or_else(|_| PathBuf::from("."))
        .display()
        .to_string();

    Ok(ShellBootstrap {
        default_workspace,
        capabilities: capabilities
            .get("capabilities")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
            .filter_map(|value| value.as_str().map(ToOwned::to_owned))
            .collect(),
        kernel_version: kernel.kernel_version().to_string(),
    })
}

#[tauri::command]
fn workspace_snapshot(state: State<'_, ShellState>, root: String) -> Result<Value, String> {
    invoke_kernel(&state, "workspace/snapshot", json!({ "root": root }))
}

#[tauri::command]
fn workspace_list_directory(
    state: State<'_, ShellState>,
    root: String,
    path: Option<String>,
) -> Result<Value, String> {
    invoke_kernel(
        &state,
        "workspace/listDirectory",
        json!({
            "root": root,
            "path": path.unwrap_or_default()
        }),
    )
}

#[tauri::command]
fn workspace_index_cached(state: State<'_, ShellState>, root: String) -> Result<Value, String> {
    invoke_kernel(&state, "workspace/indexCached", json!({ "root": root }))
}

#[tauri::command]
fn workspace_search_files(
    state: State<'_, ShellState>,
    root: String,
    query: String,
    max_results: Option<usize>,
) -> Result<Value, String> {
    invoke_kernel(
        &state,
        "search/files",
        json!({
            "root": root,
            "query": query,
            "maxResults": max_results.unwrap_or(20)
        }),
    )
}

#[tauri::command]
fn workspace_search_text(
    state: State<'_, ShellState>,
    root: String,
    query: String,
    max_results: Option<usize>,
) -> Result<Value, String> {
    invoke_kernel(
        &state,
        "search/text",
        json!({
            "root": root,
            "query": query,
            "maxResults": max_results.unwrap_or(20)
        }),
    )
}

#[tauri::command]
fn workspace_context(
    state: State<'_, ShellState>,
    root: String,
    query: String,
) -> Result<Value, String> {
    invoke_kernel(
        &state,
        "workspace/context",
        json!({
            "root": root,
            "query": query,
            "maxFiles": 8,
            "maxTextMatches": 12
        }),
    )
}

#[tauri::command]
fn workspace_watch_status(state: State<'_, ShellState>, root: String) -> Result<Value, String> {
    invoke_kernel(&state, "workspace/watch/status", json!({ "root": root }))
}

#[tauri::command]
fn file_read_text(state: State<'_, ShellState>, path: String) -> Result<Value, String> {
    invoke_kernel(&state, "file/readText", json!({ "path": path }))
}

#[tauri::command]
fn file_write_text(
    state: State<'_, ShellState>,
    path: String,
    content: String,
) -> Result<Value, String> {
    invoke_kernel(
        &state,
        "file/writeText",
        json!({
            "path": path,
            "content": content
        }),
    )
}

#[tauri::command]
fn git_status(state: State<'_, ShellState>, root: String) -> Result<Value, String> {
    invoke_kernel(&state, "git/status", json!({ "root": root }))
}

#[tauri::command]
fn project_overview(
    state: State<'_, ShellState>,
    root: String,
    query: String,
) -> Result<Value, String> {
    invoke_kernel(&state, "project/overview", json!({ "root": root, "query": query }))
}

fn invoke_kernel(state: &State<'_, ShellState>, method: &str, params: Value) -> Result<Value, String> {
    let mut kernel = state.kernel.lock().map_err(|error| error.to_string())?;
    kernel.invoke(method, params).map_err(|error| error.to_string())
}

fn main() {
    tauri::Builder::default()
        .manage(ShellState::default())
        .invoke_handler(tauri::generate_handler![
            bootstrap_shell,
            workspace_snapshot,
            workspace_list_directory,
            workspace_index_cached,
            workspace_search_files,
            workspace_search_text,
            workspace_context,
            workspace_watch_status,
            file_read_text,
            file_write_text,
            git_status,
            project_overview
        ])
        .run(tauri::generate_context!())
        .expect("failed to run CitrusTerm Tauri shell");
}
