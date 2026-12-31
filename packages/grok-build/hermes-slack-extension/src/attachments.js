const path = require('node:path');
const vscode = require('vscode');
const { MAX_FILE_BYTES, MAX_FILES } = require('./slack');

const SENSITIVE = /^(\.env(\..+)?|\.netrc|\.npmrc|\.pypirc|credentials|id_(rsa|dsa|ecdsa|ed25519)|.+\.(pem|key|p12|pfx|keystore))$/i;

/**
 * Files are read when the message is sent. Selections keep the text as it was when added.
 * @typedef {{id: string, name: string, source: string, uri: vscode.Uri, text?: string}} Attachment
 */

/**
 * Attachment list and drop target. This is a native tree because VS Code does not reliably
 * deliver Explorer drags to webviews (microsoft/vscode#339278).
 * @implements {vscode.TreeDataProvider<Attachment | 'hint'>}
 * @implements {vscode.TreeDragAndDropController<Attachment | 'hint'>}
 */
class Attachments {
  constructor() {
    /** @type {Attachment[]} */
    this.items = [];
    this.changed = new vscode.EventEmitter();
    this.onDidChangeTreeData = this.changed.event;
    this.dropMimeTypes = ['text/uri-list', 'files'];
    this.dragMimeTypes = [];
  }

  /** @returns {(Attachment | 'hint')[]} */
  getChildren(element) {
    // The hint row keeps the tree visible: an empty tree may not accept drops.
    return element ? [] : ['hint', ...this.items];
  }

  getTreeItem(element) {
    if (element === 'hint') {
      const hint = new vscode.TreeItem('Drop files here');
      hint.iconPath = new vscode.ThemeIcon('cloud-upload');
      return hint;
    }
    const item = new vscode.TreeItem(element.name);
    item.id = element.id;
    item.description = element.source;
    item.tooltip = element.source;
    item.contextValue = 'attachment';
    item.iconPath = new vscode.ThemeIcon(element.text === undefined ? 'file' : 'selection');
    return item;
  }

  async handleDrop(_target, dataTransfer) {
    const list = await dataTransfer.get('text/uri-list')?.asString();
    const uris = (list ?? '')
      .split(/\r?\n/)
      .filter((line) => line && !line.startsWith('#'))
      .map((line) => vscode.Uri.parse(line, true));
    if (!uris.length) {
      dataTransfer.forEach((item) => {
        const uri = item.asFile()?.uri;
        if (uri) uris.push(uri);
      });
    }
    if (!uris.length) {
      vscode.window.showWarningMessage('That drop did not contain any files.');
      return;
    }
    await this.addFiles(uris);
  }

  /** @param {vscode.Uri[]} uris */
  async addFiles(uris) {
    const problems = [];
    for (const uri of uris) {
      const source = vscode.workspace.asRelativePath(uri);
      try {
        const stat = await vscode.workspace.fs.stat(uri);
        if (stat.type & vscode.FileType.Directory) problems.push(`${source} is a folder`);
        else if (stat.size > MAX_FILE_BYTES) problems.push(`${source} is over 20 MB`);
        else this.add({ id: uri.toString(), name: path.posix.basename(uri.path), source, uri }, problems);
      } catch {
        problems.push(`${source} cannot be read`);
      }
    }
    if (problems.length) vscode.window.showWarningMessage(`Not added: ${problems.join('; ')}.`);
  }

  /** @param {vscode.TextEditor} editor */
  addSelection(editor) {
    const { document } = editor;
    const problems = [];
    for (const selection of editor.selections) {
      if (selection.isEmpty) continue;
      const start = selection.start.line + 1;
      // A selection ending at column 0 does not include that last line.
      const end = selection.end.character === 0 ? selection.end.line : selection.end.line + 1;
      const file = path.posix.parse(document.uri.path);
      this.add(
        {
          id: `${document.uri}#L${start}-${end}:${selection.start.character}-${selection.end.character}`,
          name: `${file.name}.L${start}-${end}${file.ext || '.txt'}`,
          source: `${vscode.workspace.asRelativePath(document.uri)} lines ${start}-${end}`,
          uri: document.uri,
          text: document.getText(selection),
        },
        problems
      );
    }
    if (problems.length) vscode.window.showWarningMessage(`Not added: ${problems.join('; ')}.`);
  }

  /** @param {Attachment} attachment @param {string[]} problems */
  add(attachment, problems) {
    const existing = this.items.findIndex((item) => item.id === attachment.id);
    if (existing >= 0) this.items[existing] = attachment;
    else if (this.items.length >= MAX_FILES) problems.push(`${attachment.source} is past the ${MAX_FILES}-file limit`);
    else this.items.push(attachment);
    this.changed.fire(undefined);
  }

  /** @param {Attachment[]} attachments */
  remove(attachments) {
    this.items = this.items.filter((item) => !attachments.includes(item));
    this.changed.fire(undefined);
  }

  /** @param {Attachment[]} attachments */
  sensitive(attachments) {
    return attachments.filter((item) => SENSITIVE.test(path.posix.basename(item.uri.path)));
  }

  /** @param {Attachment[]} attachments */
  read(attachments) {
    return Promise.all(
      attachments.map(async (item) => {
        // Prefer the open editor's text, so unsaved edits are included.
        const dirty = vscode.workspace.textDocuments.find((d) => d.isDirty && d.uri.toString() === item.uri.toString());
        const text = item.text ?? dirty?.getText();
        const data = text === undefined ? await vscode.workspace.fs.readFile(item.uri) : new TextEncoder().encode(text);
        if (!data.byteLength) throw new Error(`${item.source} is empty. Slack does not accept empty files.`);
        if (data.byteLength > MAX_FILE_BYTES) throw new Error(`${item.source} is over 20 MB.`);
        const unsaved = item.text === undefined && dirty ? ' (unsaved edits)' : '';
        return { name: item.name, source: item.source + unsaved, data };
      })
    );
  }
}

module.exports = { Attachments };
