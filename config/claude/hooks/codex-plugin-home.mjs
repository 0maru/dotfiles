#!/usr/bin/env node
// PreToolUse(Bash) hook: codex-plugin-cc の companion だけを ~/.codex-cc の CODEX_HOME で動かす。
// プラグインの task スレッドは --resume 用に保存されるため、~/.codex に置くと
// Codex デスクトップアプリのサイドメニューに並んでしまう。
// `node` で始まる形を保ち、sandbox の excludedCommands（node *codex-companion.mjs*）に合わせる。
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const envFile = path.join(os.homedir(), ".codex-cc", "claude-plugin.env");
const companionCall = /\bnode\s+(?=["']?[^\s"']*codex-companion\.mjs)/;

let raw = "";
for await (const chunk of process.stdin) raw += chunk;
const toolInput = JSON.parse(raw || "{}").tool_input ?? {};
const command = toolInput.command ?? "";

// setup-link.sh を実行していないマシンでは何もしない。
if (!companionCall.test(command) || command.includes("--env-file") || !fs.existsSync(envFile)) {
  process.exit(0);
}

process.stdout.write(
  JSON.stringify({
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      updatedInput: { ...toolInput, command: command.replace(companionCall, `node --env-file="${envFile}" `) },
    },
  }),
);
