const {test} = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const root = path.resolve(__dirname, "../..");
const context = vm.createContext({});
for (const script of ["goal-report-data.js", "goal-report.js"]) {
  vm.runInContext(fs.readFileSync(path.join(root, "Preview", script), "utf8"), context);
}

test("the offline scoring rules match the rules bundled with the Apple app", () => {
  const source = require(path.join(root, "BodyNoteCore/Sources/BodyNoteCore/Resources/goal-report.json"));
  assert.deepEqual(JSON.parse(vm.runInContext("JSON.stringify(goalReportRules)", context)), source);
});

test("a goal report distinguishes personal scores from plans, cancelled goals and other players", () => {
  const examples = require(path.join(root, "BodyNoteCore/Tests/BodyNoteCoreTests/Fixtures/goal-reports.json"));
  for (const note of examples.scored) assert.equal(context.reportsPersonalGoal({note}), true, note);
  for (const note of examples.other) assert.equal(context.reportsPersonalGoal({note}), false, note);
});

test("notes are recognized independently of workout fields, old missing fields and exercise names", () => {
  assert.equal(context.reportsPersonalGoal(undefined), false);
  assert.equal(context.reportsPersonalGoal({note: null}), false);
  assert.equal(context.reportsPersonalGoal({exercises: [{name: "득점했다"}], followUp: "골 넣었다"}), false);
  for (const field of ["before", "after", "note"]) assert.equal(context.reportsPersonalGoal({[field]: "골넣었다"}), true);
  assert.equal(context.reportsPersonalGoal({exercises: [{note: "골 넣었다"}]}), true);
  assert.equal(context.reportsPersonalGoal({after: "골을", note: "넣었다"}), false);
});
