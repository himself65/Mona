const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");
const portrait = document.querySelector("#cat img");
const tricks = document.querySelectorAll("[data-action]");
const reaction = document.querySelector("#reaction");
const duration = {knead: 1536, peek: 1472, hug: 1504, dance: 1656, meow: 1104};
let currentAnimation = 0;
let finish;

function rest() {
  currentAnimation++;
  clearTimeout(finish);
  portrait.onload = null;
  portrait.src = reducedMotion.matches ? "assets/stand.webp" : "assets/idle.webp";
  tricks.forEach(button => button.classList.remove("active"));
  reaction.textContent = "";
}

function perform(name, selected) {
  const token = ++currentAnimation;
  clearTimeout(finish);
  tricks.forEach(button => button.classList.toggle("active", button === selected));
  reaction.textContent = selected ? selected.textContent : "Meow!";
  // Keep the last frame visible while the next trick loads.
  const next = new Image();
  next.onload = () => {
    if (token !== currentAnimation) return;
    portrait.src = next.src;
    finish = setTimeout(rest, duration[name]);
  };
  next.onerror = () => { if (token === currentAnimation) rest(); };
  next.src = "assets/" + name + ".webp";
}

tricks.forEach(button => button.onclick = () => perform(button.dataset.action, button));
document.querySelector("#cat").onclick = () => perform("meow");
rest();

const film = document.querySelector("#film");
const dialog = document.querySelector("dialog");
const clip = document.querySelector("#demo");
const toggle = document.querySelector("#toggle");
const scenes = document.querySelectorAll("[data-scene]");
let inView = false;
let autoPlay = !reducedMotion.matches;

function syncClip() {
  if (inView && autoPlay && !dialog.open && !document.hidden) {
    clip.play().catch(() => {});
  } else {
    clip.pause();
  }
}
function updateButton() {
  toggle.setAttribute("aria-label", clip.paused ? "Play scene" : "Pause scene");
  toggle.classList.toggle("playing", !clip.paused);
}
clip.onpause = clip.onplay = updateButton;
toggle.onclick = () => {
  autoPlay = clip.paused;
  syncClip();
};
scenes.forEach(button => button.onclick = () => {
  const name = button.dataset.scene;
  scenes.forEach(tab => tab.setAttribute("aria-pressed", String(tab === button)));
  document.querySelectorAll("[data-caption]").forEach(item => item.hidden = item.dataset.caption !== name);
  clip.poster = "assets/" + name + ".jpg";
  clip.src = "assets/" + name + ".mp4";
  autoPlay = true;
  syncClip();
});
new IntersectionObserver(([entry]) => {
  inView = entry.isIntersecting;
  syncClip();
}, {threshold: 0.2}).observe(clip);
reducedMotion.onchange = () => {
  rest();
  autoPlay = !reducedMotion.matches;
  syncClip();
};
document.addEventListener("visibilitychange", syncClip);
document.querySelector("#watch").onclick = () => {
  dialog.showModal();
  syncClip();
  film.play().catch(() => {});
};
document.querySelector("#close").onclick = () => dialog.close();
dialog.onclick = event => {
  if (event.target === dialog) dialog.close();
};
dialog.onclose = () => {
  film.pause();
  syncClip();
};
function openInstallNotes() {
  if (location.hash === "#install") document.querySelector("#install").open = true;
}
document.querySelector('a[href="#install"]').onclick = () => document.querySelector("#install").open = true;
window.addEventListener("hashchange", openInstallNotes);
openInstallNotes();
