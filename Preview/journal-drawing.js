"use strict";

let inkSession;
const drawingTemplates = {
  blank:"백지", hockeyFull:"전체 코트", hockeyHalf:"하프 코트", hockeyQuarter:"25yd 쿼터 코트"
};
function drawingView() {
  const courts = Object.entries(drawingTemplates).filter(([id])=>id!=="blank")
    .map(([id,title])=>`<option value="${id}">${title}</option>`).join("");
  return backButton()+heading("그림 그리기")
    + `<div class="drawing-tools"><label>그리기 템플릿 <select id="drawing-template"><option value="blank">${drawingTemplates.blank}</option>`
    + `<optgroup label="필드하키">${courts}</optgroup></select></label>`
    + '<label>펜 색상 <input type="color" id="ink-color" value="#174e41"></label>'
    + button("되돌리기","drawing-undo","secondary")+'</div>'
    + '<canvas id="journal-ink" width="1024" height="768" aria-label="일지 그림 캔버스"></canvas>'
    + '<p id="drawing-status" class="muted" role="status"></p>'
    + '<button id="drawing-retry" type="button" class="secondary" hidden>코트 다시 불러오기</button>'
    + button("일지에 첨부","drawing-attach","primary wide");
}
function paintStroke(context, stroke) {
  const p = stroke.points;
  context.fillStyle = context.strokeStyle = stroke.color;
  context.lineWidth = 4;
  context.lineCap = context.lineJoin = "round";
  if (p.length===2) {
    context.beginPath(); context.arc(p[0],p[1],2,0,Math.PI*2); context.fill();
    return;
  }
  context.beginPath(); context.moveTo(p[0],p[1]);
  for (let i=2;i<p.length;i+=2) context.lineTo(p[i],p[i+1]);
  context.stroke();
}
function paintJournalDrawing(session) {
  const {canvas,strokes} = session, context = canvas.getContext("2d");
  context.fillStyle = "#fff";
  context.fillRect(0,0,canvas.width,canvas.height);
  if (session.board) context.drawImage(session.board,0,0,canvas.width,canvas.height);
  for (const stroke of strokes) paintStroke(context,stroke);
}
function hasDrawingContent(session) {
  return session.template!=="blank" || session.strokes.length>0;
}
async function loadDrawingBoard(session) {
  const image = session.template==="blank" ? null : new Image();
  session.board = null;
  session.boardError = false;
  session.loadingBoard = image;
  paintJournalDrawing(session);
  updateDrawingButtons();
  if (!image) return;
  let loaded = false;
  try {
    // The packaged data URL keeps the canvas exportable when opened directly from disk.
    image.src = hockeyBoardArt[session.template];
    await image.decode();
    loaded = true;
  } catch { /* The selected board can be retried without changing the saved strokes. */ }
  if (inkSession!==session || session.loadingBoard!==image) return;
  session.loadingBoard = null;
  session.boardError = !loaded;
  if (loaded) session.board = image;
  paintJournalDrawing(session);
  updateDrawingButtons();
}
function updateDrawingButtons() {
  const session = inkSession;
  if (!session?.canvas.isConnected) return;
  const busy = attachmentJobs.has(session.entry.id);
  const locked = busy || !!session.readError;
  const unready = !!session.loadingBoard || session.boardError;
  $("#drawing-template").disabled = locked;
  $("#ink-color").disabled = locked || unready;
  $("[data-action=drawing-undo]").disabled = locked || !session.strokes.length;
  $("[data-action=drawing-attach]").disabled = locked || unready || !hasDrawingContent(session);
  $("#drawing-retry").hidden = !session.boardError;
  $("#drawing-status").textContent = session.readError || (busy ? "그림을 첨부하는 중…" :
    session.boardError ? "코트를 열 수 없어요. 다시 불러오거나 배경을 바꿔 주세요." :
    session.loadingBoard ? "코트를 여는 중…" :
    session.unsaved ? "그림 초안을 저장하지 못했어요. 저장 공간을 확인해 주세요." :
    session.linkFailed ? "그림이 아직 일지 초안에 저장되지 않았어요." :
    session.linkPending ? "그림 초안을 저장하는 중…" :
    session.dirty ? "입력을 멈추면 3초 후 임시 저장돼요." :
    hasDrawingContent(session) ? "그림 초안을 저장했어요." : "");
}
function saveSketch(session) {
  const previous = session.entry.workingSketch;
  const next = hasDrawingContent(session) ? uid() : null;
  try {
    // Save the board and strokes together before publishing the new immutable reference.
    const sketch = session.template==="blank" ? session.strokes : {template:session.template,strokes:session.strokes};
    if (next) localStorage.setItem(sketchPrefix+next,JSON.stringify(sketch));
  } catch {
    session.unsaved = true;
    updateDrawingButtons();
    return false;
  }
  if (next) session.entry.workingSketch = next;
  else delete session.entry.workingSketch;
  session.dirty = false;
  session.unsaved = false;
  session.linkPending = true;
  window.dispatchEvent(new CustomEvent("journal-sketch-save",{detail:{session,previous}}));
  updateDrawingButtons();
  return true;
}
function linkSketchToDraft(session) {
  session.linkFailed = !persistEditor(session.parent);
  session.linkPending = false;
  updateDrawingButtons();
  return !session.linkFailed;
}
listenToWrites(window,"journal-sketch-save",(_event,{session,previous})=>{
  if (draft===session.entry && pages.includes(session.parent) && linkSketchToDraft(session)) {
    if (previous) retireJournalMedia([sketchPrefix+previous]);
    updateMediaPins();
  }
},event=>event.detail);
function finishActiveStroke() {
  const session = inkSession;
  if (session?.pointer == null) return;
  session.pointer = null;
  session.dirty = true;
  scheduleEditorSave();
  updateDrawingButtons();
}
function flushJournalDrawing() {
  const session = inkSession;
  if (!session?.canvas.isConnected) return true;
  finishActiveStroke();
  if ((session.dirty || session.unsaved) && !saveSketch(session)) return false;
  return !(session.linkFailed || session.linkPending) || linkSketchToDraft(session);
}
function mountJournalDrawing() {
  const canvas = $("#journal-ink");
  if (!canvas) { inkSession = null; return; }
  const session = {canvas,entry:draft,parent:pages.at(-2),pointer:null,strokes:[],unsaved:false,template:"blank"};
  inkSession = session;
  if (draft.workingSketch) {
    try {
      const raw = localStorage.getItem(sketchPrefix+draft.workingSketch);
      const sketch = raw && JSON.parse(raw);
      const template = Array.isArray(sketch) ? "blank" : sketch?.template;
      const strokes = Array.isArray(sketch) ? sketch : sketch?.strokes;
      if (!Object.hasOwn(drawingTemplates,template) || !Array.isArray(strokes) ||
          !strokes.every(s=>typeof s?.color==="string" && Array.isArray(s.points) &&
              s.points.length>=2 && s.points.length%2===0 && s.points.every(Number.isFinite))) throw Error();
      session.template = template;
      session.strokes = strokes;
      if (strokes.length) $("#ink-color").value = strokes.at(-1).color;
    } catch { session.readError = "그림 초안을 열 수 없어요. 뒤로 가서 다시 열어 주세요."; }
  }
  const selector = $("#drawing-template");
  selector.value = session.template;
  selector.addEventListener("change",()=>{
    if (!Object.hasOwn(drawingTemplates,selector.value) || selector.value===session.template || selector.disabled) return;
    finishActiveStroke();
    session.template = selector.value;
    saveSketch(session);
    void loadDrawingBoard(session);
  });
  $("#drawing-retry").addEventListener("click",()=>void loadDrawingBoard(session));
  void loadDrawingBoard(session);
  function appendPoint(event) {
    const r = canvas.getBoundingClientRect(), points = session.strokes.at(-1).points;
    const x = Math.round(Math.max(0,Math.min(canvas.width,(event.clientX-r.left)*canvas.width/r.width)));
    const y = Math.round(Math.max(0,Math.min(canvas.height,(event.clientY-r.top)*canvas.height/r.height)));
    if (points.length<2 || points.at(-2)!==x || points.at(-1)!==y) points.push(x,y);
  }
  canvas.addEventListener("pointerdown",e=>{
    if (e.button!==0 || session.pointer!=null || session.readError || session.loadingBoard ||
        session.boardError || attachmentJobs.has(draft.id)) return;
    e.preventDefault();
    session.pointer = e.pointerId;
    clearTimeout(editorSaveTimer);
    canvas.setPointerCapture(e.pointerId);
    session.strokes.push({color:$("#ink-color").value,points:[]});
    appendPoint(e);
    paintStroke(canvas.getContext("2d"),session.strokes.at(-1));
  });
  canvas.addEventListener("pointermove",e=>{
    if (session.pointer!==e.pointerId) return;
    const stroke = session.strokes.at(-1), start = stroke.points.length-2;
    for (const point of e.getCoalescedEvents?.() ?? []) appendPoint(point);
    appendPoint(e);
    paintStroke(canvas.getContext("2d"),{color:stroke.color,points:stroke.points.slice(start)});
  });
  canvas.addEventListener("pointerup",e=>{
    if (session.pointer!==e.pointerId) return;
    appendPoint(e);
    finishActiveStroke();
    paintJournalDrawing(session);
  });
  canvas.addEventListener("lostpointercapture",e=>{
    if (session.pointer===e.pointerId) finishActiveStroke();
  });
}
function undoJournalStroke() {
  if (!inkSession?.strokes.length || attachmentJobs.has(inkSession.entry.id)) return;
  finishActiveStroke();
  inkSession.strokes.pop();
  paintJournalDrawing(inkSession);
  inkSession.dirty = true;
  scheduleEditorSave();
  updateDrawingButtons();
}
function attachJournalDrawing() {
  if (!inkSession || inkSession.readError || inkSession.loadingBoard || inkSession.boardError || !hasDrawingContent(inkSession)) return;
  finishActiveStroke();
  const {parent,canvas,entry} = inkSession;
  void attachToJournal(parent,"drawing",async()=>[await canvasBlob(canvas,"image/png")],entry.workingSketch);
}
