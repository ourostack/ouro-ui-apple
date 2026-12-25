// CI only: keep a record of how the Mac is doing, and send it off the Mac every minute, while a job's tests run.
//
//   node scripts/ci-mac-record.mjs <folder> <artifact name> [file to send along...]
//
// Some Macs stop in the middle of a Duo job: seven of nine hung jobs never answered GitHub again, and GitHub keeps no log and
// runs no later step for those (#518). An artifact that is already uploaded stays, so this uploads one while the job runs.
// It takes turns between two names, because replacing one deletes it first and the Mac may stop right then.
//
// mac.log gets a line every 5 s. A gap says the Mac, or only this script, stopped: `clock` is the time of day that passed and
// `ran` what the Mac's own counter says. That counter runs on through sleep, so the times it last slept and woke are beside
// it; whether it stands still when the virtual machine is paused from outside isn't known.
//
// Start it from actions/github-script, whose process holds the token an upload needs; a `run:` step has none.
import { execFile, spawn } from "node:child_process";
import { appendFileSync, copyFileSync, existsSync, mkdirSync } from "node:fs";
import os from "node:os";
import path from "node:path";

const [folder, artifact, ...along] = process.argv.slice(2);
const beat = Number(process.env.OURO_RECORD_BEAT ?? 5) * 1000;
const send = Number(process.env.OURO_RECORD_SEND ?? 60) * 1000;
const uploader = process.env.OURO_RECORD_UPLOADER
  ?? path.join(process.env.RUNNER_WORKSPACE ?? "", "..", "_actions/actions/upload-artifact/v4/dist/upload/index.js");
mkdirSync(folder, { recursive: true });
const log = path.join(folder, "mac.log");
const say = (line) => appendFileSync(log, `${new Date().toISOString()} ${line}\n`);

/** What a command prints, or why it didn't, within 15 s: a Mac in trouble may never answer. */
const ask = (command, ...args) => new Promise((done) =>
  execFile(command, args, { timeout: 15_000, killSignal: "SIGKILL" }, (error, out) => done(error ? `no answer (${error.code ?? error.signal})` : out.trim())));

/** Memory, swap and the busiest processes: what a line made without starting a process can't tell. */
async function look() {
  const [pressure, swap, times, cpu, memory] = await Promise.all([
    ask("sysctl", "-n", "kern.memorystatus_vm_pressure_level"), ask("sysctl", "-n", "vm.swapusage"), ask("sysctl", "kern.boottime", "kern.sleeptime", "kern.waketime"),
    ask("ps", "-Arcwwxo", "pcpu=,pid=,comm="), ask("ps", "-Amcwwxo", "rss=,pid=,comm="),
  ]);
  const top = (list) => list.split("\n").slice(0, 5).map((line) => line.trim().replace(/\s+/g, " ")).join(", ");
  say(`  pressure ${pressure} | swap ${swap} | ${times.replace(/kern\.|\{.*?\} /g, "").replaceAll("\n", ", ")} | cpu %: ${top(cpu)} | memory KB: ${top(memory)}`);
}

let turn = 0, sending = false;
function upload() {
  if (sending) return;
  sending = true;
  for (const file of along) if (existsSync(file)) copyFileSync(file, path.join(folder, path.basename(file)));
  const name = `${artifact}-${turn++ % 2 ? "b" : "a"}`;
  const child = spawn(process.execPath, [uploader], {
    timeout: 120_000, killSignal: "SIGKILL", stdio: ["ignore", "ignore", "pipe"],
    env: { ...process.env, GITHUB_OUTPUT: "", INPUT_NAME: name, INPUT_PATH: folder, INPUT_OVERWRITE: "true", "INPUT_IF-NO-FILES-FOUND": "warn",
      "INPUT_RETENTION-DAYS": "7", "INPUT_COMPRESSION-LEVEL": "6", "INPUT_INCLUDE-HIDDEN-FILES": "false" },
  });
  let wrong = "";
  child.stderr.on("data", (some) => { wrong = (wrong + some).slice(-300); });
  child.on("error", (error) => { wrong = error.message; });
  child.on("close", (code) => { sending = false; say(code === 0 ? `  sent as ${name}` : `  not sent (${code}): ${wrong.trim()}`); });
}

let clock = Date.now(), ran = performance.now(), beats = 0;
say(`started on ${os.hostname()}, ${os.cpus().length} cores, ${Math.round(os.totalmem() / 2 ** 20)} MB`);
setInterval(() => {
  const now = Date.now(), counted = performance.now();
  const passed = now - clock, own = counted - ran;
  clock = now; ran = counted;
  say(`load ${os.loadavg().map((n) => n.toFixed(1)).join(" ")} free ${Math.round(os.freemem() / 2 ** 20)} MB`);
  if (passed > beat * 3) say(`GAP: clock ${(passed / 1000).toFixed(0)} s, ran ${(own / 1000).toFixed(0)} s`);
  if (beats++ % 4 === 0 || passed > beat * 3) look();
}, beat);
look();
upload();
setInterval(upload, send);
