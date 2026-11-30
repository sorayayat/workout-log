const {test} = require("node:test");
const assert = require("node:assert/strict");
const {readFileSync} = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const context = vm.createContext({});
for (const file of ["exercise-catalog-data.js", "exercise-library.js", "exercise-activity.js"]) {
  vm.runInContext(readFileSync(path.join(__dirname, "..", file), "utf8"), context);
}
test("hockey activity belongs to a movement and ignores the recorded skin", () => {
  for (const name of ["필드 하키 경기", "슈팅", "패스 연습", "드리블 훈련", "Field hockey", "PUSH-PASS DRILLS"]) {
    assert.equal(context.isFieldHockeyActivity({name, sport: "running"}), true, name);
  }
  for (const name of ["스쿼트", "Squat", "메디신볼 패스", "경기", ""]) {
    assert.equal(context.isFieldHockeyActivity({name, sport: "fieldHockey"}), false, name);
  }
  assert.equal(context.isFieldHockeyActivity({name: "2대1 탈압박", activityOverride: "fieldHockey"}), true);
  assert.equal(context.isFieldHockeyActivity({name: "슈팅", activityOverride: "general"}), false);
  assert.equal(context.isFieldHockeyActivity({name: "정확도", drill: {sport: "fieldHockey"}}), true);
});
