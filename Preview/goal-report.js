"use strict";

const goalReportMatcher = (() => {
  const rules = goalReportRules;
  const phrases = rules.reports.map(source => source.replaceAll("{past}", rules.pastEnding));
  const statements = new RegExp(rules.statement, "gu");
  const reports = new RegExp("(?:" + phrases.join("|") + ")(?![가-힣a-z0-9])", "giu");
  const actors = new RegExp(rules.actor, "giu");
  const ignoredPrefix = new RegExp(rules.ignoredPrefix, "iu");
  const ignoredSuffix = new RegExp(rules.ignoredSuffix, "iu");

  return function recognizes(text) {
    if (typeof text !== "string" || !text) return false;
    for (const [sentence] of text.normalize("NFKC").matchAll(statements)) {
      if (sentence.endsWith("?")) continue;
      for (const match of sentence.matchAll(reports)) {
        const prefix = sentence.slice(0, match.index);
        const suffix = sentence.slice(match.index + match[0].length);
        if (ignoredPrefix.test(prefix) || ignoredSuffix.test(suffix)) continue;
        // The last named speaker wins. Group 1 is present only for an explicit other player.
        const lastActor = Array.from(prefix.matchAll(actors)).at(-1);
        if (!lastActor?.[1]) return true;
      }
    }
    return false;
  };
})();

function reportsPersonalGoal(entry) {
  return !!entry && ([entry.note, entry.after, entry.before].some(goalReportMatcher)
    || (entry.exercises ?? []).some(exercise => goalReportMatcher(exercise?.note)));
}
