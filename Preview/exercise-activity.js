"use strict";

const hockeyActivityNames = new Set(exerciseCatalog.fieldHockeyActivityNames.map(catalogKey));
const hockeyActivityPrefixes = ["필드하키", "하키", "fieldhockey", "hockey"];
const hockeyPracticeSuffixes = ["훈련", "연습", "드릴", "training", "practice", "drills", "drill"];

function inferredExerciseActivity(exercise) {
  if (exercise.drill) return exercise.drill.sport === "fieldHockey" ? "fieldHockey" : "general";
  const key = catalogKey(exercise.name ?? "");
  if (hockeyActivityPrefixes.some(prefix => key.startsWith(prefix)) || hockeyActivityNames.has(key)) return "fieldHockey";
  for (const suffix of hockeyPracticeSuffixes) {
    if (key.endsWith(suffix) && hockeyActivityNames.has(key.slice(0, -suffix.length))) return "fieldHockey";
  }
  return "general";
}

function isFieldHockeyActivity(exercise) {
  return (exercise.activityOverride || inferredExerciseActivity(exercise)) === "fieldHockey";
}
