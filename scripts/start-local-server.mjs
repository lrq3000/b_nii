import { spawnSync, spawn } from "node:child_process";

function commandExists(command) {
  const check = spawnSync(command, ["--version"], { stdio: "ignore", shell: false });
  return check.status === 0;
}

const runtime = commandExists("bun") ? "bun" : "node";
const args = ["./scripts/static-server.mjs", ...process.argv.slice(2)];

console.log(`Starting local server with ${runtime}...`);
const child = spawn(runtime, args, {
  stdio: "inherit",
  shell: false
});

child.on("exit", (code, signal) => {
  if (signal) {
    process.exit(1);
    return;
  }
  process.exit(code ?? 0);
});
