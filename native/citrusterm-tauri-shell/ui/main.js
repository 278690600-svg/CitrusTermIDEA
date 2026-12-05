const workspaceRootInput = document.getElementById("workspaceRoot");
const workspaceQueryInput = document.getElementById("workspaceQuery");
const fileTree = document.getElementById("fileTree");
const explorerMeta = document.getElementById("explorerMeta");
const editorTitle = document.getElementById("editorTitle");
const editorMeta = document.getElementById("editorMeta");
const editorArea = document.getElementById("editorArea");
const saveFileButton = document.getElementById("saveFileButton");
const reloadFileButton = document.getElementById("reloadFileButton");
const statusText = document.getElementById("statusText");
const kernelVersion = document.getElementById("kernelVersion");
const capabilitiesList = document.getElementById("capabilitiesList");
const capabilityCount = document.getElementById("capabilityCount");
const summaryGrid = document.getElementById("summaryGrid");
const resultList = document.getElementById("resultList");
const resultOutput = document.getElementById("resultOutput");

const state = {
  workspaceRoot: ".",
  query: "kernel",
  activeFile: null,
  activeContent: "",
  treeEntries: new Map(),
  expanded: new Set([""]),
  bootstrap: null,
  projectOverview: null,
  lastSearchType: null
};

function tauriInvoke(command, payload = {}) {
  const tauri = window.__TAURI__;
  if (!tauri || !tauri.core || typeof tauri.core.invoke !== "function") {
    throw new Error("Tauri global API is unavailable.");
  }

  return tauri.core.invoke(command, payload);
}

function setStatus(text, tone = "idle") {
  statusText.textContent = text;
  statusText.dataset.tone = tone;
}

function getWorkspaceRoot() {
  return workspaceRootInput.value.trim() || state.workspaceRoot || ".";
}

function getQuery() {
  return workspaceQueryInput.value.trim() || "kernel";
}

function renderInspector(value) {
  resultOutput.textContent = JSON.stringify(value, null, 2);
}

function renderBootstrap(data) {
  kernelVersion.textContent = `Rust kernel ${data.kernel_version}`;
  capabilityCount.textContent = `${data.capabilities.length} capabilities`;
  capabilitiesList.replaceChildren(
    ...data.capabilities.map(capability => {
      const item = document.createElement("li");
      item.textContent = capability;
      return item;
    })
  );
}

function setActiveFileMeta(path, bytes) {
  editorTitle.textContent = path ? path.split(/[\\/]/).pop() : "No file selected";
  editorMeta.textContent = path ? `${path} · ${bytes} bytes` : "Pick a file from the explorer to open it.";
}

function setEditorEnabled(enabled) {
  saveFileButton.disabled = !enabled;
  reloadFileButton.disabled = !enabled;
  editorArea.disabled = !enabled;
}

function updateExplorerMeta() {
  const rootEntries = state.treeEntries.get("") || [];
  explorerMeta.textContent = `${rootEntries.length} root items`;
}

function createTreeNode(entry, depth = 0) {
  const row = document.createElement("div");
  row.className = `tree-row ${entry.kind}`;
  row.style.paddingLeft = `${depth * 16 + 8}px`;

  const caret = document.createElement("button");
  caret.className = "tree-caret";
  caret.textContent = entry.kind === "directory" ? (state.expanded.has(entry.path) ? "▾" : "▸") : "·";
  caret.disabled = entry.kind !== "directory";
  row.appendChild(caret);

  const label = document.createElement("button");
  label.className = "tree-label";
  if (state.activeFile?.path === entry.absolutePath) {
    label.classList.add("active");
  }
  label.innerHTML = `<span class="tree-name">${entry.name}</span>`;
  row.appendChild(label);

  if (entry.kind === "file") {
    const size = document.createElement("span");
    size.className = "tree-size";
    size.textContent = entry.bytes > 0 ? `${Math.max(1, Math.round(entry.bytes / 1024))} KB` : "";
    row.appendChild(size);
  }

  if (entry.kind === "directory") {
    caret.addEventListener("click", () => {
      void toggleDirectory(entry.path);
    });
    label.addEventListener("click", () => {
      void toggleDirectory(entry.path);
    });
  } else {
    label.addEventListener("click", () => {
      void openFile(entry.absolutePath, entry.path);
    });
  }

  const fragment = document.createDocumentFragment();
  fragment.appendChild(row);

  if (entry.kind === "directory" && state.expanded.has(entry.path)) {
    const children = state.treeEntries.get(entry.path) || [];
    children.forEach(child => {
      fragment.appendChild(createTreeNode(child, depth + 1));
    });
  }

  return fragment;
}

function renderTree() {
  const rootEntries = state.treeEntries.get("") || [];
  fileTree.replaceChildren();
  if (!rootEntries.length) {
    const empty = document.createElement("div");
    empty.className = "tree-empty";
    empty.textContent = "Workspace is empty or not loaded yet.";
    fileTree.appendChild(empty);
    updateExplorerMeta();
    return;
  }

  const fragment = document.createDocumentFragment();
  rootEntries.forEach(entry => {
    fragment.appendChild(createTreeNode(entry, 0));
  });
  fileTree.appendChild(fragment);
  updateExplorerMeta();
}

function renderSummary(overview) {
  const git = overview?.git || {};
  const index = overview?.index?.index || {};
  const cards = [
    { label: "Branch", value: git.branch || "N/A" },
    { label: "Files Indexed", value: index.indexedFiles ?? index.files ?? 0 },
    { label: "Modified", value: git.modified ?? 0 },
    { label: "Untracked", value: git.untracked ?? 0 },
    { label: "Directories", value: overview?.snapshot?.directories ?? 0 },
    { label: "Top Match", value: overview?.context?.fileMatches?.[0]?.path || "None" }
  ];

  summaryGrid.replaceChildren(
    ...cards.map(card => {
      const item = document.createElement("div");
      item.className = "summary-item";
      item.innerHTML = `<span>${card.label}</span><strong>${card.value}</strong>`;
      return item;
    })
  );
}

function renderSearchResults(kind, rows) {
  state.lastSearchType = kind;
  resultList.replaceChildren();

  if (!rows.length) {
    resultList.className = "result-list empty";
    resultList.textContent = "No matches found.";
    return;
  }

  resultList.className = "result-list";
  const fragment = document.createDocumentFragment();
  rows.forEach(row => {
    const button = document.createElement("button");
    button.className = "result-item";
    const title = row.path || row.absolutePath || "unknown";
    const subtitle = row.preview || row.line ? `Line ${row.line}: ${row.preview || ""}` : `${row.bytes || 0} bytes`;
    button.innerHTML = `<strong>${title}</strong><span>${subtitle}</span>`;
    button.addEventListener("click", () => {
      const path = row.absolutePath || row.path;
      if (path) {
        void openFile(path, row.path || path, row.line);
      }
    });
    fragment.appendChild(button);
  });
  resultList.appendChild(fragment);
}

async function loadDirectory(relativePath = "") {
  const root = getWorkspaceRoot();
  const result = await tauriInvoke("workspace_list_directory", {
    root,
    path: relativePath || null
  });
  state.treeEntries.set(relativePath, result.entries || []);
  renderTree();
  return result;
}

async function toggleDirectory(relativePath) {
  if (state.expanded.has(relativePath)) {
    state.expanded.delete(relativePath);
    renderTree();
    return;
  }

  state.expanded.add(relativePath);
  if (!state.treeEntries.has(relativePath)) {
    setStatus(`Loading ${relativePath || "workspace"}...`, "busy");
    try {
      await loadDirectory(relativePath);
      setStatus(`Opened ${relativePath || "workspace"}`, "ok");
    } catch (error) {
      renderInspector({ error: String(error), path: relativePath });
      setStatus("Explorer load failed", "error");
    }
  } else {
    renderTree();
  }
}

async function openFile(absolutePath, displayPath, lineNumber) {
  setStatus(`Opening ${displayPath}...`, "busy");
  try {
    const result = await tauriInvoke("file_read_text", { path: absolutePath });
    state.activeFile = {
      path: absolutePath,
      displayPath: displayPath || absolutePath
    };
    state.activeContent = result.content;
    editorArea.value = result.content;
    setActiveFileMeta(displayPath || absolutePath, result.bytes || result.content.length);
    setEditorEnabled(true);
    renderTree();
    renderInspector({ opened: displayPath || absolutePath, lineNumber: lineNumber || null });
    setStatus(`Opened ${displayPath}`, "ok");
    if (lineNumber) {
      const lines = result.content.split("\n");
      let offset = 0;
      for (let index = 0; index < Math.max(0, lineNumber - 1) && index < lines.length; index += 1) {
        offset += lines[index].length + 1;
      }
      editorArea.focus();
      editorArea.setSelectionRange(offset, offset);
    }
  } catch (error) {
    renderInspector({ error: String(error), path: absolutePath });
    setStatus("Open file failed", "error");
  }
}

async function saveFile() {
  if (!state.activeFile) {
    return;
  }

  setStatus(`Saving ${state.activeFile.displayPath}...`, "busy");
  try {
    const result = await tauriInvoke("file_write_text", {
      path: state.activeFile.path,
      content: editorArea.value
    });
    state.activeContent = editorArea.value;
    renderInspector(result);
    setActiveFileMeta(state.activeFile.displayPath, result.bytes);
    setStatus(`Saved ${state.activeFile.displayPath}`, "ok");
  } catch (error) {
    renderInspector({ error: String(error), path: state.activeFile.path });
    setStatus("Save failed", "error");
  }
}

async function reloadFile() {
  if (!state.activeFile) {
    return;
  }

  await openFile(state.activeFile.path, state.activeFile.displayPath);
}

async function refreshWorkbench() {
  state.workspaceRoot = getWorkspaceRoot();
  state.query = getQuery();
  state.treeEntries.clear();
  state.expanded = new Set([""]);
  await loadDirectory("");
  await refreshOverview();
}

async function refreshOverview() {
  const root = getWorkspaceRoot();
  const query = getQuery();
  setStatus("Refreshing project overview...", "busy");
  try {
    const overview = await tauriInvoke("project_overview", { root, query });
    state.projectOverview = overview;
    renderSummary(overview);
    renderInspector(overview);
    setStatus("Project overview ready", "ok");
  } catch (error) {
    renderInspector({ error: String(error), root, query });
    setStatus("Project overview failed", "error");
  }
}

async function runSearch(kind) {
  const root = getWorkspaceRoot();
  const query = getQuery();
  setStatus(`Running ${kind} search...`, "busy");

  try {
    let result;
    if (kind === "files") {
      result = await tauriInvoke("workspace_search_files", { root, query, maxResults: 20 });
      renderSearchResults(kind, result.results || []);
    } else {
      result = await tauriInvoke("workspace_search_text", { root, query, maxResults: 20 });
      renderSearchResults(kind, result.results || []);
    }
    renderInspector(result);
    setStatus(`${kind} search finished`, "ok");
  } catch (error) {
    renderInspector({ error: String(error), root, query, kind });
    setStatus(`${kind} search failed`, "error");
  }
}

async function prepareContext() {
  const root = getWorkspaceRoot();
  const query = getQuery();
  setStatus("Preparing workspace context...", "busy");
  try {
    const result = await tauriInvoke("workspace_context", { root, query });
    renderSearchResults("context", [
      ...(result.fileMatches || []),
      ...(result.textMatches || [])
    ]);
    renderInspector(result);
    setStatus("Workspace context ready", "ok");
  } catch (error) {
    renderInspector({ error: String(error), root, query });
    setStatus("Context preparation failed", "error");
  }
}

async function showWatchStatus() {
  const root = getWorkspaceRoot();
  setStatus("Fetching watch status...", "busy");
  try {
    const result = await tauriInvoke("workspace_watch_status", { root });
    renderInspector(result);
    setStatus("Watch status ready", "ok");
  } catch (error) {
    renderInspector({ error: String(error), root });
    setStatus("Watch status failed", "error");
  }
}

async function bootstrap() {
  try {
    setStatus("Booting kernel...", "busy");
    const data = await tauriInvoke("bootstrap_shell");
    state.bootstrap = data;
    state.workspaceRoot = data.default_workspace;
    workspaceRootInput.value = data.default_workspace;
    workspaceQueryInput.value = state.query;
    renderBootstrap(data);
    await refreshWorkbench();
  } catch (error) {
    renderInspector({ error: String(error) });
    setStatus("Bootstrap failed", "error");
  }
}

document.getElementById("refreshExplorerButton").addEventListener("click", () => {
  void refreshWorkbench();
});
document.getElementById("overviewButton").addEventListener("click", () => {
  void refreshOverview();
});
document.getElementById("contextButton").addEventListener("click", () => {
  void prepareContext();
});
document.getElementById("refreshSummaryButton").addEventListener("click", () => {
  void refreshOverview();
});
document.getElementById("searchFilesButton").addEventListener("click", () => {
  void runSearch("files");
});
document.getElementById("searchTextButton").addEventListener("click", () => {
  void runSearch("text");
});
document.getElementById("watchButton").addEventListener("click", () => {
  void showWatchStatus();
});
saveFileButton.addEventListener("click", () => {
  void saveFile();
});
reloadFileButton.addEventListener("click", () => {
  void reloadFile();
});
editorArea.addEventListener("input", () => {
  if (!state.activeFile) {
    return;
  }
  const dirty = editorArea.value !== state.activeContent;
  editorTitle.textContent = dirty
    ? `${state.activeFile.displayPath.split(/[\\/]/).pop()} *`
    : state.activeFile.displayPath.split(/[\\/]/).pop();
});

setEditorEnabled(false);
void bootstrap();
