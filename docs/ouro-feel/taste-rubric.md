# Taste rubric: what still needs a human-quality eye

Run Ouro Feel first. Every genre in [README.md](README.md) has a deterministic check; a taste review that re-tests one
of them by hand is wasted. This list is what the checks cannot judge. Review on a device where it says so, and say in
the review which device or simulator you used, cold or warm, and which observations are inference.

## Before you design a screen

- [ ] Nothing opens over the screen unless the person did something to open it: no sheet, alert, cover or permission
      question at launch, after an update or on a timer. Ari, 2026-12-25: "yeah dude popups just answer a question nobody
      had asked yet. gross" Ask first: **has the person asked this yet?** If not, the words belong at the moment they
      would. The rule is core's
      [things open when asked](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/opens-when-asked.md).

- [ ] A page stays until the person closes it. Picking an answer never closes it, however sure you are that it was the last
      one. Ari, 2026-12-26: "clicked my thing on the scale and whole thing got dismissed!"

- [ ] You can say the one thing somebody new comes to this screen for, and it is the first thing they see. Ari, 2026-12-25:
      "restraint is important, this is meant to be an app folks can grok immediately." For everything else on it, ask:
      **what would somebody new lose if this weren't here?** If the answer is nothing, or nothing yet, leave it out or put it
      where they will look for it.
- [ ] You have counted the taps from opening the app to finishing its main job, and questioned every screen on the way that
      can be passed with nothing changed on it. Ari, 2026-12-26: "we want to minimize clicks, no?" Ask: **what would most
      people change here?** If nothing, put what it shows on the screen before and let that screen's button finish. A
      screen that needs a real choice, or shows a cost or a loss before it's final, is worth its tap. The rule is core's
      [as few taps as the job needs](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/fewest-taps.md).
- [ ] On a screen about somebody else, you can tell who is there now, what they did and which of your things they did it to.
      Ari, 2026-12-27, about a line saying a friend "left you something": "would he have any idea what i was talking about
      if i asked him" Go through it once as each person, and ask: **would they know what this is about if somebody brought
      it up?** The rule is core's
      [when somebody else is in it](https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/other-people.md).
- [ ] Every character in a scene acts alive. Ari, 2026-12-28, about a second character standing beside a lively one: "it can't just
      be static cuz that's weird!" Take each one by itself, the quiet ones first: watch it, then touch it.
      Ask: **what here looks as if it has a life, but doesn't act that way?** Name each one whose face and pose never change by
      themselves, or that does nothing when you touch it. Give it a finding of its own: taking away its touch, or sending a poke to the right
      one, still leaves it frozen. One that changes by itself and answers a touch is alive. It needn't talk, or answer every
      choice you make or everything the others do. A changed face or pose is enough, and is all it should do with Reduce Motion
      on. A face in a logo, an avatar or an emoji is a picture, and stays one.
- [ ] Each symbol means one thing in the whole app, and a control does what it says when you press it.

The item about characters was tried on fresh reviewers before it was added (2026-12-29): two made-up scenes, two models, four
tries each. When the frozen character simply ignored them, the rubric without the item named it in
[6 of 16 reviews](https://github.com/ourostack/ouro-ui/actions/runs/52495041364), never as a finding of its own. With the item
it was named in [16 of 16](https://github.com/ourostack/ouro-ui/actions/runs/52683384226), each time as its own finding. So was
one whose poke moved the other character, and one that stood still until poked, 16 of 16 each. In 48 reviews of scenes with
nothing frozen, none said a character didn't act alive (the model sorting the reports flagged two; read by hand, both were
passes). An
[earlier wording](https://github.com/ourostack/ouro-ui/actions/runs/52516983015) drew 11 false complaints in 48: 5 because it
asked too much of a character, and 6 because the trial's own scene sent some pokes to the wrong one. Both were fixed and tried
again on these same scenes, so they are a friendly test. When a real screen gets past it, add what happened here.

## Before you start

- [ ] The Feel checks for this build ran and passed, cold (`scripts/ouro-feel-cold.sh`), and you have their reports.
- [ ] You know what the app is for and who the screen serves; judge against that, not against a generic app.

## Motion character (a device, ProMotion if you can)

- [ ] Springs feel physical: a quick flick goes far, a slow drag stays close, nothing overshoots like rubber.
- [ ] Interrupting a motion (tap or drag mid-flight) turns it around from where it is, not from where it started.
- [ ] Motion tells you where things came from and went; a sheet rises from what opened it, a back swipe reveals what
      is behind.
- [ ] Durations feel deliberate. Feel measures settle time; only a person can say whether 0.4 s feels lazy here.
- [ ] A checkbox or switch moves as it changes: the tick draws or the thumb slides. Feel can't judge this on Apple: the
      change can be over between two screenshots, and an app's clock can't step the system's animations. On the web,
      Ouro check's `still-toggle` does. `OuroSwitch` and `OuroCheckbox` move on their own.
- [ ] Reduce Motion still feels designed (crossfades, not jumps).

## Touch and haptics (a device)

- [ ] Each haptic means something and matches its weight: a selection tick, a success, a warning. None for nothing.
- [ ] Targets feel generous for thumbs, especially at the screen's bottom corners and in landscape.
- [ ] Press states answer at once; a control never feels dead for a beat.

## Visual craft

- [ ] Type has a hierarchy you can read at a glance; Dynamic Type at the largest size still looks composed.
- [ ] Spacing has a rhythm; edges and baselines line up; nothing looks nudged.
- [ ] Light, dark and Increase Contrast each look intended, not inverted.
- [ ] Empty, loading and error states have the same care as the full state.
- [ ] You have looked at every shape the app draws itself at full size, filling the screen. `FeelOutline.check` finds a
      bend where two lines meet; only a person sees a lump in a curve or a shape that is simply ugly.
- [ ] No unnecessary cards: content sits in the open unless it really is a separate object.

## Platform fit

- [ ] It feels like an Apple app: system controls where people expect them, standard gestures doing standard things.
- [ ] Words are plain, short and in the app's voice; buttons say what they do.
- [ ] iPad, landscape and any foldable posture are designed layouts, not stretched phones.

## Before the build goes out

- [ ] For every screen whose words are new or changed, a stranger has said back what it means, and your answer to what
      they got wrong is in the pull request: what you changed, or why you left it.

Write what each screen is for first, as facts a person should come away with. Then run
`python3 scripts/feel-say-back.py screens.json` (the script says what goes in the file) and put the report in the pull
request. Fresh models get only the picture. A weak one reads it three times and is compared with what you wrote; a strong one lists
the words it had to guess at. It blocks nothing, because it isn't reliable enough to:

- The weak reader got something wrong on Poopalz's news sheet
  ([#191](https://github.com/ourostack/poopalz/pull/191)) in 6 of 6 reads, taking "the same loo" for a real toilet.
- It also misread screens we thought were fine: 3 of 11 in most of their reads. So a wrong answer is a question for you,
  not a verdict.
- The strong reader got every fact right on that sheet, so it can't say whether words are clear. Its list of guesses is
  the useful part.
- With clearer words the weak reader got the sheet right 6 times in 6, but those words were close to the facts it was
  compared with, which made it a friendly test. It is also the only unclear screen tried so far. When the next one turns
  up, run it through unchanged and add the result here.

- [ ] You have read what grew since the last release, and what got in a newcomer's way, and your answer to each is in the
      pull request: what you took out, or why it stays.

`scripts/feel-too-much.py` writes that report from the pages an app's Feel test saved (`feel.savePages()`), on this build and on the
last release. It lists what is new to press, what can't be used yet, every place each emoji appears, and, with
`--read`, what three fresh models named as in their way and how many named it. It blocks nothing and calls no screen too
much, because no number we tried can tell (2026-12-25, Poopalz's busy screens against four calm ones picked beforehand):

- Choices on the first screenful: the calm screens had 4, 8, 8 and 11; the busy feed had 2. Height and words overlapped too.
- How many things a fresh model named: 0 to 2 on the calm screens on average, 0.7 to 4 on the busy ones, and about the same for
  two builds of which one had grown.
- The same screen against its own last version did work: the counts named each thing that had been added.
- On Poopalz's main against its last TestFlight build (2026-12-25) it named three of the four things a person had listed
  as too much. The fourth was in the first run, which nobody had saved; the report now says when that is missing, and
  with the first run saved all three readers named it. The
  readers hadn't seen that list, but the counts had been changed after an earlier look at it, and it is one app.
- Two things all three readers named in one run were named by two of them in the next, on the same screens. So read 2 of 3
  and 3 of 3 alike.

- On Poopalz's next change (2026-12-25, `less-at-once`) the counts only got better: Me went from 2.7 screens to 1.6 and from
  15 choices to 7. The readers caught two faults on the screens it changed: a full-height sheet with no way to close it, and
  a Back button too pale to read. When a fix to that button hadn't worked, one reader of three named it, so look at the
  pictures yourself as well.

What it can't see: a control an app draws by hand reads as one thing, however many choices it holds, and an emoji drawn as a
picture reads as none. The counts have yet to find something nobody had already listed. When they do, add it here.

- [ ] You know how many taps the main job takes now and took in the last release, and your answer to each page a reader said
      people only tap through is in the pull request: what you moved, or why it stays.

The same report counts them, from the steps the Feel test saved with `feel.savePage("Main job 1: …")`: the screen the app opens on, before
any tap, then one after each tap.
With `--read`, three fresh models see those steps in order and name the pages people would only tap through. The builder
decides; it blocks nothing. A count can't pick the page out: a payment page and a pointless page both let you straight
through.

## Surprise and delight

- [ ] Something made you smile, and it would still be welcome the hundredth time.
- [ ] Nothing feels like a template; the app has a point of view.

## Writing it up

For each item that fails, give the screen, what you did, what you expected, and a screenshot or short film. Mark
anything you reasoned rather than saw as inference. If a failure is a genre Feel covers (a jump, a missing way back),
add a Feel check that catches it before you file it; the check, not the review, should catch it next time.
