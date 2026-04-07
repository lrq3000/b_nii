import { Niivue } from "https://cdn.jsdelivr.net/npm/@niivue/niivue/+esm";

const examSelect = document.getElementById("examSelect");
const sequenceSelect = document.getElementById("sequenceSelect");
const loadedExamEl = document.getElementById("loadedExam");
const loadedSequenceEl = document.getElementById("loadedSequence");
const sidecarRawEl = document.getElementById("sidecarRaw");
const sidecarTableEl = document.getElementById("sidecarTable");

const nv = new Niivue({
  show3Dcrosshair: true,
  backColor: [0, 0, 0, 1],
  crosshairColor: [1, 0.2, 0.2, 1]
});

await nv.attachTo("glCanvas");

function byLabel(a, b) {
  return String(a.label).localeCompare(String(b.label), undefined, { numeric: true, sensitivity: "base" });
}

function toDisplayValue(value) {
  if (value === null || value === undefined) return "";
  if (typeof value === "object") return JSON.stringify(value);
  return String(value);
}

function renderSidecarTable(sidecar) {
  sidecarTableEl.innerHTML = "";

  const entries = Object.entries(sidecar || {}).sort((a, b) => a[0].localeCompare(b[0]));
  if (entries.length === 0) {
    sidecarTableEl.textContent = "No sidecar data available.";
    return;
  }

  for (const [key, value] of entries) {
    const row = document.createElement("div");
    row.className = "meta-row";

    const keyEl = document.createElement("div");
    keyEl.className = "meta-key";
    keyEl.textContent = key;

    const valueEl = document.createElement("div");
    valueEl.className = "meta-value";
    valueEl.textContent = toDisplayValue(value);

    row.appendChild(keyEl);
    row.appendChild(valueEl);
    sidecarTableEl.appendChild(row);
  }
}

function populateExamOptions(exams) {
  examSelect.innerHTML = "";
  for (const exam of exams) {
    const option = document.createElement("option");
    option.value = exam.id;
    option.textContent = exam.label;
    examSelect.appendChild(option);
  }
}

function populateSequenceOptions(exam) {
  sequenceSelect.innerHTML = "";
  const sequences = [...(exam.sequences || [])].sort(byLabel);

  for (const sequence of sequences) {
    const option = document.createElement("option");
    option.value = sequence.id;
    option.textContent = sequence.label;
    sequenceSelect.appendChild(option);
  }
}

async function loadSequence(exam, sequence) {
  loadedExamEl.textContent = exam.label;
  loadedSequenceEl.textContent = sequence.label;

  renderSidecarTable(sequence.sidecar || {});
  sidecarRawEl.textContent = JSON.stringify(sequence.sidecar || {}, null, 2);

  await nv.loadVolumes([
    {
      url: sequence.niftiPath,
      name: `${exam.label} / ${sequence.label}`
    }
  ]);
}

async function init() {
  const response = await fetch("./nii/index.json", { cache: "no-cache" });
  if (!response.ok) {
    throw new Error(`Failed to load nii/index.json (${response.status})`);
  }

  const index = await response.json();
  const exams = [...(index.exams || [])].sort(byLabel);

  if (exams.length === 0) {
    throw new Error("No exams found in nii/index.json");
  }

  populateExamOptions(exams);

  function getCurrentExam() {
    return exams.find((exam) => exam.id === examSelect.value) || exams[0];
  }

  function getCurrentSequence(exam) {
    const sequences = exam.sequences || [];
    return sequences.find((seq) => seq.id === sequenceSelect.value) || sequences[0];
  }

  async function syncExamSelection() {
    const exam = getCurrentExam();
    populateSequenceOptions(exam);
    const sequence = getCurrentSequence(exam);
    if (!sequence) return;
    await loadSequence(exam, sequence);
  }

  examSelect.addEventListener("change", async () => {
    await syncExamSelection();
  });

  sequenceSelect.addEventListener("change", async () => {
    const exam = getCurrentExam();
    const sequence = getCurrentSequence(exam);
    if (!sequence) return;
    await loadSequence(exam, sequence);
  });

  await syncExamSelection();
}

init().catch((error) => {
  loadedExamEl.textContent = "Error";
  loadedSequenceEl.textContent = "Error";
  sidecarTableEl.textContent = error.message;
  sidecarRawEl.textContent = error.stack || error.message;
  console.error(error);
});
