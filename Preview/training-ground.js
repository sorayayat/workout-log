"use strict";

const animals = { cat: "고양이", dog: "강아지", rabbit: "토끼", raccoon: "너구리" };
// The key order matches the four sport rows in each motion sheet.
const sports = { running: "러닝", fieldHockey: "필드하키", weightTraining: "웨이트", basic: "기초 재활" };
const retiredSports = { soccer: "축구", basketball: "농구" };
const gear = { running: "👟", fieldHockey: "🏑", weightTraining: "🏋️", basic: "✚" };
const assetRoot = "../BodyNote/Assets.xcassets/";
const xpPerLevel = 100;
const motions = { idle:"대기", stretch:"스트레칭", ready:"준비", run:"달리기", levelUp:"성장" };
let fieldMotion = null;
let motionTimer;
let levelReward = false;

function showMotion(value, duration, reward = false) {
  clearTimeout(motionTimer);
  fieldMotion = value;
  levelReward = reward;
  const redraw = () => {
    const ground = $(".hero:not([data-preview])");
    if (ground) ground.outerHTML = scene();
    const portrait = $(".ground-shortcut .record-portrait");
    if (portrait) portrait.outerHTML = groundPortrait(fieldAthlete());
  };
  redraw();
  motionTimer = setTimeout(() => {
    fieldMotion = null;
    levelReward = false;
    redraw();
  }, duration);
}

function athlete(notebook = book) {
  const saved = notebook.athlete || {};
  return { animal: Object.hasOwn(animals, saved.animal) ? saved.animal : "cat",
    sport: Object.hasOwn(sports, saved.sport) ? saved.sport : "running" };
}

function recordAppearance(entry, fallback = athlete()) {
  if (entry.recordedAthlete) return athlete({ athlete: entry.recordedAthlete });
  const skin = Object.hasOwn(sports, entry.sport) ? entry.sport :
    Object.hasOwn(retiredSports, entry.sport) ? "running" : fallback.sport;
  return { animal: fallback.animal, sport: skin };
}

function recordPortrait(a, motion) {
  return `<span class="record-portrait" data-animal="${a.animal}" data-skin="${a.sport}" aria-hidden="true">${motion ? motionPlayer(a.animal,a.sport,motion) : sprite(a.animal,a.sport)}</span>`;
}
function fieldAthlete(recent = latest().find(entry=>entry.kind!=="rest")) {
  return recent ? recordAppearance(recent) : athlete();
}
function groundPortrait(a) {
  const animate = (fieldMotion==="run" || fieldMotion==="levelUp") && !matchMedia("(prefers-reduced-motion: reduce)").matches;
  return recordPortrait(a,animate ? fieldMotion : null);
}
function setKit(animal, sport, control) {
  if (!Object.hasOwn(animals, animal) || !Object.hasOwn(sports, sport)) return;
  const next = structuredClone(book);
  next.athlete = { animal, sport };
  if (!save(next)) return false;
  const position = trainingControlPosition(control);
  if (!book.entries.some((entry) => entry.kind !== "rest")) showMotion("ready",850);
  if (["today","profile","adventure","coach"].includes(page().view)) render();
  else renderLocker();
  restoreTrainingPosition(position);
  return true;
}
function sprite(animal, sport) {
  return `<img class="sprite" src="${assetRoot}${animal}-${sport}.imageset/art.png" alt="">`;
}
function poseSprite(animal, sport, motion) {
  if (motion === "idle") return sprite(animal,sport);
  const col = Object.keys(animals).indexOf(animal), row = Object.keys(sports).indexOf(sport);
  return `<i class="pose-sprite" aria-hidden="true" style="background-image:url('${assetRoot}Motion-${motion}.imageset/art.png');background-position:${col*100/3}% ${row*100/3}%"></i>`;
}
function goalCelebration(appearance, receipt) {
  const {animal,sport} = appearance;
  return `<span class="goal-celebration" data-animal="${animal}" data-skin="${sport}">
    <span class="goal-scorer" role="img" aria-label="${animals[animal]} · ${sports[sport]}">${poseSprite(animal,sport,"levelUp")}</span>
    <span class="goal-receipt"><strong>골!</strong><span>${esc(receipt)}</span></span></span>`;
}
function motionPlayer(animal, sport, motion) {
  let alternate = "";
  if (motion === "run") alternate = poseSprite(animal, sport, "runContact");
  if (motion === "levelUp") alternate = sprite(animal, sport);
  return `<span class="motion-player" data-motion="${motion}">${poseSprite(animal,sport,motion)}${alternate}</span>`;
}
function motionChoices() {
  const a = athlete();
  const selected = page().view==="profile" ? lockerMotion() : null;
  return Object.entries(motions).map(([value,title]) =>
    `<button data-action="motion" data-value="${value}" aria-pressed="${selected===value}">${motionPlayer(a.animal,a.sport,value)}<b>${title}</b></button>`).join("");
}
function lockerMotion() {
  return Object.hasOwn(motions,page().motion) ? page().motion : "stretch";
}
function focusLockerPreview() {
  const screen = $("#screen"), title = $("#locker-preview-title");
  window.scrollTo(0,0);
  screen.scrollTop += title.getBoundingClientRect().top-screen.getBoundingClientRect().top-8;
  title.focus({preventScroll:true});
}
function playPreview(motion, control) {
  if (!Object.hasOwn(motions, motion)) return;
  if (page().view!=="profile") { go("profile",{motion},control); return; }
  page().motion = motion;
  saveRoute(true);
  document.querySelectorAll('.motion-list [data-action="motion"]').forEach((button) => {
    button.setAttribute("aria-pressed", String(button.dataset.value === motion));
  });
  $("#screen .hero[data-preview]").outerHTML = scene(motion);
  if (control.closest(".controls")) focusLockerPreview();
}
function canvasIcon(name) { return `<canvas data-icon="${name}" aria-hidden="true"></canvas>`; }

function paintIcons() {
  const paths = {
    ranking: "M7 3 H17 V9 Q17 15 12 15 Q7 15 7 9 Z M7 5 H3 Q3 12 8 12 M17 5 H21 Q21 12 16 12 M12 15 V20 M8 21 H16",
    bell: "M4 16.5 Q6.5 15.5 6.5 12 V10 A5.5 5.5 0 0 1 17.5 10 V12 Q17.5 15.5 20 16.5 V18 H4 Z M10 20 Q12 23 14 20",
    person: "M16.5 7 A4.5 4.5 0 1 1 7.5 7 A4.5 4.5 0 1 1 16.5 7 M3.5 21 Q3.5 14 9.5 14 H14.5 Q20.5 14 20.5 21 Z",
    calendar: "M4 6 H20 V20 H4 Z M8 3 V8 M16 3 V8 M4 10 H20 M8 14 H9 M13 14 H14 M10 17 H11",
    journal: "M5 3 H17 Q20 3 20 6 V21 H7 Q4 21 4 18 V5 Q4 3 5 3 Z M8 8 H16 M8 12 H16 M8 16 H14",
    coach: "M3 4 H21 V16 H10 L5 20 V16 H3 Z M7 8 H17 M7 12 H14",
    adventure: "M2 20 L9 10 L13 15 L16 11 L22 20 Z M14 11 V3 M14 3 L20 4 L17 7 L14 7",
    info: "M21 12 A9 9 0 1 1 3 12 A9 9 0 1 1 21 12 M12 11 V16 M12 8 V8.3",
    dumbbell: "M2 8 H4 V16 H2 Z M5.5 5.5 H8.5 V18.5 H5.5 Z M10 10.5 H14 V13.5 H10 Z M15.5 5.5 H18.5 V18.5 H15.5 Z M20 8 H22 V16 H20 Z"
  };
  document.querySelectorAll("canvas[data-icon]").forEach((canvas) => {
    canvas.width = canvas.height = 72;
    const ctx = canvas.getContext("2d");
    ctx.scale(3,3);
    ctx.lineWidth = 1.8;
    ctx.lineCap = ctx.lineJoin = "round";
    ctx.fillStyle = ctx.strokeStyle = getComputedStyle(canvas).color;
    const path = new Path2D(paths[canvas.dataset.icon]);
    if (canvas.dataset.icon === "dumbbell") ctx.fill(path); else ctx.stroke(path);
  });
}

function scene(preview = null) {
  const recent = preview ? null : latest().find((entry) => entry.kind !== "rest");
  const a = recent ? recordAppearance(recent) : athlete(), s = stats();
  const resting = book.entries.some((e) => e.kind === "rest" && e.day === dayKey());
  const playback = preview || fieldMotion;
  const motion = playback || (resting ? "idle" : "stretch");
  const stamps = Array.from({length: Math.min(5,s.days)}, (_,i) =>
    `<i class="stamp" style="left:${67.1+i*5.65}%">✓</i>`).join("");
  const zone = s.matArea ? "매트 구역 개방" : s.days >= 3 ? "콘 코스 개방" : "";
  return `<div class="hero" ${preview ? "data-preview" : ""} data-motion="${motion}" data-animal="${a.animal}" data-sport="${a.sport}"><div class="scene-art"><img class="track" src="${assetRoot}TrainingTrack.imageset/art.png"
      alt="기초 훈련장의 ${sports[a.sport]} 복장을 입은 ${animals[a.animal]}, ${motions[motion]}, 도장 ${Math.min(s.days,5)}개">
    <div class="field-player${playback ? " playing" : ""}">${motionPlayer(a.animal,a.sport,motion)}</div>
    <div aria-hidden="true">${stamps}</div>${zone ? `<span class="zone-tag">${zone}</span>` : ""}
    ${recent ? `<span class="record-skin-tag">최근 훈련 · ${sports[a.sport]} 스킨</span>` : ""}
    ${!preview && levelReward ? '<span class="level-tag">✦ 레벨 업!</span>' : ""}${resting ? '<span class="rest-tag">휴식일</span>' : ""}</div></div>`;
}
function progressPanel() {
  const s = stats(), within = s.xp % xpPerLevel;
  return `<div class="xp-card"><div class="spread"><b class="xp">Lv. ${s.level} · ${s.xp} XP</b>
    <small>다음 레벨까지 ${xpPerLevel-within} XP</small></div>
    <progress aria-label="다음 레벨 진행도" value="${within}" max="${xpPerLevel}"></progress></div>`;
}

function outfitCard(animal, sport, forAnimal = false) {
  const current = athlete();
  const selected = forAnimal ? current.animal === animal : current.sport === sport;
  const label = forAnimal ? animals[animal] : sports[sport];
  return `<button class="outfit" data-action="${forAnimal ? "animal" : "sport"}" data-value="${forAnimal ? animal : sport}"
    aria-pressed="${selected}" aria-label="${label}"><span class="outfit-tile">${sprite(animal,sport)}
    ${selected ? '<i aria-hidden="true">✓</i>' : ""}</span><b>${forAnimal ? "" : `<span aria-hidden="true">${gear[sport]}</span> `}${label}</b></button>`;
}

function trainingHome() {
  const recent = latest().find(entry=>entry.kind!=="rest"), player = fieldAthlete(recent);
  const s = stats();
  const routine = findRoutine(book, book.defaultRoutineID);
  const unread = book.lastReadTrainingDays !== s.days;
  return `<header class="app-head"><b>${canvasIcon("dumbbell")}운동일지</b><span>
    <button class="icon-button" data-action="news" aria-label="${unread ? "새 훈련 소식" : "훈련 소식"}">
      ${canvasIcon("bell")}${unread ? '<i class="unread"></i>' : ""}</button>
    <button class="locker-link" data-action="profile">${canvasIcon("person")}선수·스킨 변경</button></span></header>
    <h2 class="today-title">오늘</h2>
    ${trackingPanel()}${draftShelf()}
    <button class="row routine-home" data-action="routines"><strong>내 루틴</strong>
      ${routine ? `<span>기본 · ${esc(routine.name)}</span>` : ""}<b aria-hidden="true">›</b></button>
    <button class="row ground-shortcut" data-action="adventure">
      ${groundPortrait(player)}<span class="row-text"><strong>훈련장 보기</strong>
      <small>${recent ? "최근 훈련" : "다음 기록"} · ${animals[player.animal]} · ${sports[player.sport]}</small>
      <b>Lv. ${s.level} · ${s.xp} XP</b></span><span class="arrow" aria-hidden="true">›</span></button>
    ${book.entries.length ? button("훈련 기록판 보기","growth","secondary wide")+button("지난 기록 가져오기","pick","secondary wide")
      +"<h3>최근 기록</h3>"+rows(latest().slice(0,3)) : ""}`;
}
function recordButton() {
  const unfinished = book.drafts?.some(item=>item.view==="editor");
  return `<button class="start" data-action="new"><i aria-hidden="true">＋</i>${unfinished ? "작성 중인 기록 이어쓰기" : book.entries.length ? "오늘 훈련 기록하기" : "첫 훈련 기록하기"}<b aria-hidden="true">›</b></button>`;
}
function profileView() {
  const a = athlete();
  return backButton()+heading("선수 라커룸")
    + `<h3>선수</h3><div class="outfit-strip" role="group" aria-label="선수">${Object.keys(animals).map(name=>outfitCard(name,a.sport,true)).join("")}</div>
      <div class="sport-heading"><h3>다음 기록의 스킨</h3>${button("스킨 안내","sport-help","quiet")}</div>
      <div class="outfit-strip" role="group" aria-label="스킨">${Object.keys(sports).map(sport=>outfitCard(a.animal,sport)).join("")}</div>
      <div class="locker-preview-label"><h3 id="locker-preview-title" tabindex="-1">동작 미리보기</h3><span>${animals[a.animal]} · ${sports[a.sport]}</span></div>
      ${scene(lockerMotion())}<div class="motion-list" role="group" aria-label="동작">${motionChoices()}</div>`;
}
function newsView() {
  const s = stats();
  return backButton()+heading("회복과 훈련 소식")+muted("iPhone에서 다음 날 오전 9시 회복 알림을 켤 수 있어요.")+trackingPanel()+'<h3>훈련 기록판</h3>'+muted(s.days ?
    `재활·훈련을 ${s.days}일 기록했어요. 현재 ${s.xp} XP예요.` : "첫 재활·훈련 일지를 확정하면 첫 도장과 10 XP를 받아요.");
}
function renderLocker() {
  const a = athlete();
  $("#motion-list").innerHTML = motionChoices();
  $("#species-list").innerHTML = Object.keys(animals).map((name) =>
    `<button data-action="locker-animal" data-value="${name}" aria-pressed="${a.animal===name}">${sprite(name,a.sport)}<b>${animals[name]}</b></button>`).join("");
  $("#kit-matrix").innerHTML = Object.keys(sports).map((s) => `<div class="kit-line"><b>${sports[s]}</b>
    ${Object.keys(animals).map((name) => `<button data-action="locker-kit" data-animal="${name}" data-value="${s}"
      aria-label="${animals[name]} ${sports[s]}" aria-pressed="${a.animal===name && a.sport===s}">${sprite(name,s)}</button>`).join("")}</div>`).join("");
}
