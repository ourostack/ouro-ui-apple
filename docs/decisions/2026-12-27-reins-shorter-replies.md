# 2026-12-27: In a run given as arguments, a `do` before the last only names the actions

Status: accepted ([#564](https://github.com/ourostack/ouro-ui-apple/issues/564)).

## Context

Every Reins reply lists every action on the screen with its title, its owner and its input's JSON Schema. In the jobs fresh agents did with Spoonjoy's `spoonjoy-reins` for [#512](https://github.com/ourostack/ouro-ui-apple/issues/512), that list was about half of all the output, and it came back after every step.

The list is what lets an agent carry on without another `ls`, and on a command line an extra `ls` can cost a whole run, since every run starts the app afresh. So the question is which replies nobody reads the list in.

Four of those agents' runs are recorded in [spoonjoy-apple's `walks/`](https://github.com/spoonjoy/spoonjoy-apple/tree/main/walks). Recounted from the replies in them by a script that changed only the actions:

| What a reply sends | cook-a-recipe-first | cook-a-recipe | only-the-name | from-a-script |
| --- | --- | --- | --- | --- |
| Today: the bytes, and the actions' share | 104,680 (53%) | 44,105 (57%) | 14,703 (50%) | 28,477 (48%) |
| Schemas already sent, unchanged, marked instead of repeated | −10% | −7% | −8% | −6% |
| Whole actions already sent, unchanged, marked by name | −16% | −15% | −13% | −8% |
| **Names only, in a `do` that worked and has an argument after it** | **−37%** | **−39%** | **0%** | **0%** |
| Names only in every reply | −48% | −51% | −44% | −43% |

Marking repeats saves little because most of a run's schemas are new: they are narrowed to what is on the screen, so they change as it does.

## Decision

1. **A command line given arguments answers a `do` that worked, with another request after it, with `action_names`** (the names, in order) instead of `actions`. The agent wrote its next step before it saw this reply, so it isn't choosing from it. The rest of the screen is the same.
2. **Every other reply keeps `actions` whole:** the last one, which the agent chooses its next step from; a refusal or failure, where it needs to see what is allowed; and `ls` and `help`, which ask for it. An agent that wants the list in the middle of a run puts an `ls` there.
3. **Stdin, the socket and in-process sessions are unchanged.** There the driver can't tell whether another request is coming without waiting for it, and a client that sends one line and waits would wait for ever. It also means a script that parses replies gets one shape.
4. **The field is left out, not emptied or trimmed.** An action without `input` already means it takes none, and an empty `actions` means nothing can be done, so either would be read wrongly. A missing `actions` with `action_names` beside it can't be.
5. **It breaks one kind of client, and stays version 1.** A client that passes several arguments and reads `actions` before the last reply has to add an `ls` or send its lines on stdin; the protocol's Changes list says so. Reading such a reply into `ReinsScreen` fails, because that type is the whole screen and `actions` is required in it. We looked for such a client in ourostack's and spoonjoy's repositories (code search for `ReinsCommandLine` and `spoonjoy-reins`, 2026-12-27) and found none, and requests and every other transport are unchanged, so a new version would cost every other client a check for nothing.

What it costs: an agent that sends several steps and then wonders what else a middle screen took has to run again with an `ls` there.

## Measured again

We built Spoonjoy's tool on this change ([run](https://github.com/ourostack/ouro-ui-apple/actions/runs/52105760897)) and ran every command in the four recordings on it twice: as typed, and with the arguments sent on stdin instead, which still gets whole replies. Exit codes were the same.

| Recording | Whole replies, bytes | As built, bytes | Change |
| --- | --- | --- | --- |
| cook-a-recipe-first | 103,563 | 64,788 | −37% |
| cook-a-recipe | 43,370 | 25,946 | −40% |
| only-the-name | 9,199 | 9,199 | 0% |
| from-a-script | 27,948 | 27,948 | 0% |

A fresh agent that had only the tool then opened a recipe, changed its units, cooked a step, went forward and back and left cook mode, in five runs with nothing refused. It said what `action_names` was from the help alone and never needed an extra `ls`, because it ended each run on the screen it wanted to learn. It also noted that names alone don't tell `goBack` on a recipe from `goBack` in cook mode; their titles do, and an `ls` or the last reply has those.

## Prior art

| Find | Verdict | Why |
| --- | --- | --- |
| [Playwright MCP's `--snapshot-mode`](https://playwright.dev/mcp/snapshots) | borrow | It lets a page's snapshot be left out of an action's response, and asked for on its own. We leave out only what nobody is about to read, and choose it for the agent, who wouldn't know to ask. |
| [Loading MCP tool schemas on demand](https://www.sanity.io/glossary/deferred-mcp-tool-schema-loading) | borrow | The same split: names first, the schema when it's needed. Asking later costs an extra round trip (our inference), which is why the last reply here stays whole. |
| Revisions and diffs ([PROTOCOL.md §7](../ouro-reins/PROTOCOL.md)) | ignore here | They need a client that holds the last screen and rebuilds the next one. An agent reading a terminal does neither, and marking repeats saved 6 to 16%. |
