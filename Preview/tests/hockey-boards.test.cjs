const {test} = require("node:test");
const assert = require("node:assert/strict");
const {readFileSync} = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

test("the offline hockey boards use the same PNG bytes as the iPad app",()=>{
  const preview=path.join(__dirname,"..");
  const source=readFileSync(path.join(preview,"hockey-board-art.js"),"utf8");
  const boards=vm.runInNewContext(source+"\nhockeyBoardArt");
  const assets={hockeyFull:"HockeyFullBoard",hockeyHalf:"HockeyHalfBoard",hockeyQuarter:"HockeyQuarterBoard"};
  assert.deepEqual(Object.keys(boards).sort(),Object.keys(assets).sort());
  for (const [id,asset] of Object.entries(assets)) {
    const png=readFileSync(path.join(preview,"../BodyNote/Assets.xcassets",asset+".imageset/art.png"));
    assert.ok(boards[id]==="data:image/png;base64,"+png.toString("base64"),asset);
    assert.deepEqual([png.readUInt32BE(16),png.readUInt32BE(20)],[2048,1536]);
  }
});
