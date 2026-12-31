// From the repository root, with jq and Node installed:
// dir=$(mktemp -d)
// npm install --prefix "$dir" --ignore-scripts @actions/expressions@0.3.62 yaml@2.9.1
// cp scripts/test-comment-commands.mjs "$dir/" && node "$dir/test-comment-commands.mjs"
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { data, Evaluator, Lexer, Parser } from "@actions/expressions";
import { parse } from "yaml";

const workflow = (file) =>
	parse(readFileSync(`.github/workflows/${file}`, "utf8"));
const approval = workflow("00-comment-approve.yaml");
const review = workflow("request-codex-review.yml");
const issue_comment = { types: ["created"] };
assert.deepEqual(approval.on, {
	issue_comment,
	pull_request: {
		types: ["opened", "synchronize", "reopened", "ready_for_review"],
	},
});
assert.deepEqual(review.on, { issue_comment });
assert.deepEqual(approval.permissions, { contents: "read" });
assert.deepEqual(review.permissions, {});
assert.deepEqual(Object.keys(approval.jobs), [
	"approve",
	"approve-docs-and-config",
]);
assert.deepEqual(Object.keys(review.jobs), ["relay"]);
assert.deepEqual(approval.jobs["approve-docs-and-config"].permissions, {
	contents: "read",
	"pull-requests": "read",
});

const id = 96107941;
const user = { id, type: "User", login: "renamed-owner" };
const bot = { type: "Bot", login: "cursor[bot]" };
for (const [job, body, count] of [
	[approval.jobs.approve, "approve", 2],
	[review.jobs.relay, "/codex-review", 1],
]) {
	assert.equal(job.permissions, undefined);
	const [check, ...privileged] = job.steps;
	assert.equal(check.id, "check");
	assert.equal(privileged.length, count);
	for (const step of privileged)
		assert.equal(step.if, "steps.check.outputs.matched == 'true'");
	// Evaluate only the job expression and the jq filter. Never run a workflow shell or action.
	const expr = new Parser(
		new Lexer(job.if).lex().tokens,
		["github"],
		[],
	).parse();
	const [, filter] = check.run
		.trim()
		.match(/^jq -r '([^']+)' "\$GITHUB_EVENT_PATH" >> "\$GITHUB_OUTPUT"$/);
	const issue = { state: "open", pull_request: {} };
	const comment = { user, body };
	const event = {
		action: "created",
		issue,
		comment,
		repository: { owner: { id } },
	};
	function test(expected, patch = {}, event_name = "issue_comment") {
		const github = { event_name, event: { ...event, ...patch } };
		const context = JSON.parse(JSON.stringify({ github }), data.reviver);
		const allowed =
			new Evaluator(expr, context).evaluate().coerceString() === "true";
		const matched =
			execFileSync("jq", ["-r", filter], {
				input: JSON.stringify(github.event),
				encoding: "utf8",
			}).trim() === "matched=true";
		assert.equal(allowed && matched, expected, JSON.stringify(github));
	}
	test(true);
	test(false, {}, "pull_request");
	test(false, { action: "edited" });
	test(false, { issue: { state: "open" } });
	test(false, { issue: { ...issue, state: "closed" } });
	for (const value of [undefined, null, 0, String(id), 123]) {
		test(false, {
			comment: { body, user: { ...user, login: "y-writings", id: value } },
		});
	}
	for (const value of [body.toUpperCase(), `${body} now`, "/approve", "other"])
		test(false, { comment: { user, body: value } });
	test(false, { comment: { body, user: { ...user, type: "Bot" } } });
	test(false, { comment: { body, user: { ...bot, type: "User" } } });
	test(body === "/codex-review", { comment: { body, user: bot } });
	if (body === "/codex-review")
		test(false, { repository: { owner: { id: 123 } } });
	console.log(body, "passed");
}
