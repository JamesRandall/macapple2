// Connects VS Code's debugger to MacApple2: macapple2-mcp, inside the app,
// is the debug adapter. With --attach it opens the app, and debugs the Apple II
// in its window.

const vscode = require("vscode");
const { execFile } = require("child_process");
const fs = require("fs");
const path = require("path");

const bundleID = "com.accidentalfish.macapple2";

function findServer() {
  const set = vscode.workspace.getConfiguration("macapple2").get("server");
  if (set) return Promise.resolve(set);
  if (process.platform === "linux") {
    const places = [path.join(process.env.HOME || "", ".local/bin"), ...(process.env.PATH || "").split(path.delimiter), "/usr/bin"];
    const found = places.map((p) => path.join(p, "macapple2-mcp")).find((p) => fs.existsSync(p));
    return found ? Promise.resolve(found) : Promise.reject(new Error("MacApple2 isn't installed. Install it, or set macapple2.server to where macapple2-mcp is."));
  }
  return new Promise((resolve, reject) => {
    execFile("mdfind", [`kMDItemCFBundleIdentifier == "${bundleID}"`], (error, out) => {
      const apps = ["/Applications/MacApple2.app", ...(out || "").split("\n").filter(Boolean)];
      const found = apps.map((a) => path.join(a, "Contents/MacOS/macapple2-mcp")).find((p) => fs.existsSync(p));
      if (found) resolve(found);
      else reject(new Error("MacApple2 isn't installed. Put it in Applications, or set macapple2.server to where macapple2-mcp is."));
    });
  });
}

function activate(context) {
  context.subscriptions.push(
    vscode.debug.registerDebugAdapterDescriptorFactory("macapple2", {
      async createDebugAdapterDescriptor(session) {
        const hidden = session.configuration.request === "launch" && session.configuration.window === false;
        return new vscode.DebugAdapterExecutable(await findServer(), hidden ? ["--dap"] : ["--dap", "--attach"]);
      },
    }),
    vscode.debug.registerDebugConfigurationProvider("macapple2", {
      resolveDebugConfiguration(folder, config) {
        // F5 with no launch.json, on a source file or program.
        const file = vscode.window.activeTextEditor && vscode.window.activeTextEditor.document.fileName;
        if (!config.type && !config.request && file && /\.(asm|a65|s|bas)$/i.test(file)) {
          return { type: "macapple2", request: "launch", name: "Run on MacApple2", program: file };
        }
        return config;
      },
    })
  );
}

module.exports = { activate, deactivate() {} };
