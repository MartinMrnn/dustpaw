// The blue cat: Open Bot Avatar's own engine and fur, plus which of its states goes with what Dustpaw does.
import { mountAvatar, setPointer } from "open-bot-avatar/dom";
import { fluffy } from "open-bot-avatar/materials/fluffy";
import definition from "../gallery/cat.json";

// The library has no calm smile and no sleep: both are its resting pose with other eyes.
const content = { id: "content", pose: (ctx) => ctx.rest() };
const asleep = { id: "asleep", pose: (ctx) => ({ ...ctx.rest(2), roll: 6, pitch: 0.3, gazeX: 0, gazeY: 0.6, blink: 0, eyes: { arc: 0, slit: 1 } }) };

// Each act is a list of [state, mood, seconds]; the last one stays, or the list starts again.
const acts = {
  clean: { steps: [["idle", "happy", 3.7], [content, "happy"]] },
  busy: { steps: [["thinking", "neutral"]] },
  asking: { steps: [["waiting", "neutral"]] },
  cheering: { steps: [["done", "happy", 12], [content, "happy"]] },
  worried: { steps: [["idle", "neutral", 9], ["waiting", "neutral", 6]], loop: true },
  failed: { steps: [["blocked", "neutral"]] },
  asleep: { steps: [[asleep, "neutral"]] },
};

// One frame budget for everything the engine draws: 30 a second when the cat is busy, 20 when it only breathes,
// and never more than Dustpaw allows. Frames are most of what the app costs. A timer waits between them, because
// a pending animation frame keeps WebKit rendering at the screen's own rate.
let busy = true, limit = 30, last = 0, ids = 0;
const gap = () => 1000 / Math.min(limit, busy ? 30 : 20);
const pending = new Map();
const nextFrame = window.requestAnimationFrame.bind(window);
window.requestAnimationFrame = (draw) => {
  const id = ++ids;
  const run = (now) => { if (pending.delete(id)) { last = now; draw(now); } };
  pending.set(id, setTimeout(() => nextFrame(run), Math.max(0, last + gap() - 4 - performance.now())));
  return id;
};
window.cancelAnimationFrame = (id) => { clearTimeout(pending.get(id)); pending.delete(id); };

const avatar = mountAvatar(document.getElementById("cat"), { definition, material: fluffy, color: "#3b8cff", followPointer: true, label: "" });

let timer = 0;
function play(act, i = 0) {
  const step = act.steps[i];
  busy = ["thinking", "done"].includes(step[0]) || (step[0] === "idle" && step[1] === "happy");
  avatar.update({ state: step[0], mood: step[1] });
  const next = i + 1 < act.steps.length ? i + 1 : 0;
  if (step[2] && (next || act.loop)) timer = setTimeout(play, step[2] * 1000, act, next);
}
window.show = (name) => { clearTimeout(timer); document.body.className = name; play(acts[name]); };
window.look = (x, y) => setPointer(x === undefined ? null : { x, y });
window.pace = (fps) => { limit = fps; };
