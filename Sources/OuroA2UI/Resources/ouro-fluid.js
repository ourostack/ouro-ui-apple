// Ouro UI core v1.18.44: src/composed.mts, src/mcp-app.mts, src/a2ui.mts, src/fluid.mts as one plain script, built by scripts/fluid-conformance.mts. It sets
// globalThis.OuroFluid to every export. Never edit it: vendor it from a release by its hash.
(function (root) {
"use strict";
const structuredClone = typeof root.structuredClone === "function" ? root.structuredClone.bind(root) : (value) => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)));
const COMPOSED_VERSION = "1";

// COMPOSED_VERSION above is the version of Ouro's composed-UI tree. (No comment goes before the first statement:
// shadcn's CLI drops it when web's registry installs this file.)
//
// Ouro's own composed UI: what an agent may put on a person's screen, independent of the format it arrived in. It holds
// the component specs, the action and consent rules for a composed button, the tree every renderer draws, the
// validator for that tree, and what a press sends. Decision: docs/decisions/2026-11-14-composed-ui-own-tree.md.
//
// Formats are adapters at the edge. A2UI (src/a2ui.mts) turns a message stream into this tree, and MCP Apps
// (src/mcp-app.mts) carries a tree, or an A2UI stream, to a host. A renderer draws the tree and nothing else, so adding or
// dropping a format costs one adapter, never a renderer or a catalog.
//
// It imports nothing, so it runs in a browser, a server or a test as it is. Apps vendor it from a release as
// `ouro-composed.mts`, beside each adapter they use.

                                                                                     
                                        

// ---------------------------------------------------------------------------------------------------------------
// The components
// ---------------------------------------------------------------------------------------------------------------

/** A prop's kind: what the validator checks and what the resolver produces. */
                      
                                       
                                            
                                     
                                                                
                                                           
                                                        
                                                               
                                             
                                           
                      // DataBinding: where a field writes the person's answer, a JSON pointer

                       
                      
                     
                 
 

                                
                                                               
                      
                                        
 

const TONES = ["neutral", "info", "success", "warning", "danger"]         ;

/**
 * Ouro HX's catalog components, named as on web. A component joins only when web and Apple both render it and a
 * conformance case covers it. `ActionButton` joins an app's catalog, with the app's actions.
 */
const COMPONENTS                                          = Object.freeze({
  Card: {
    description: "A raised surface that groups one thing's content; its children stack vertically, as in a vertical Stack. Padding is 24 points and the corner is the theme's xl step, 1.4 times its scaled radius (card.spec.json).",
    props: { children: { description: "What the card holds, top to bottom.", required: true, type: { kind: "children" } } },
  },
  Stack: {
    description: "Lays children out in a column or a row with HX spacing. In a column, children keep their own width from the leading edge, and cards, images, alerts, fields and separators fill it. In a row, children keep their own size, centred on their line.",
    props: {
      children: { description: "What the stack holds, in order.", required: true, type: { kind: "children" } },
      direction: { description: "vertical stacks top to bottom; horizontal lays out a row that wraps.", type: { kind: "enum", values: ["vertical", "horizontal"], default: "vertical" } },
      gap: { description: "Space between children, from HX's spacing scale.", type: { kind: "enum", values: ["none", "small", "medium", "large"], default: "medium" } },
    },
  },
  Heading: {
    description: "A title. Level 1 is a card's or page's title, 2 a section, 3 a subsection. Their base font sizes are 30, 24 and 20 points, in the theme's heading font at semibold; they follow the person's text-size setting (standard/hx/composed-appearance.md).",
    props: {
      text: { description: "The heading's words.", required: true, type: { kind: "string" } },
      level: { description: "1, 2 or 3.", type: { kind: "level", default: 2 } },
    },
  },
  Text: {
    description: "A paragraph of plain text.",
    props: {
      text: { description: "The words, plain text without Markdown.", required: true, type: { kind: "string" } },
      tone: { description: "muted for secondary text such as a byline or a note.", type: { kind: "enum", values: ["default", "muted"], default: "default" } },
    },
  },
  Image: {
    description: "A picture with a description for people who can't see it.",
    props: {
      url: { description: "The image's https URL.", required: true, type: { kind: "string" } },
      description: { description: "What the picture shows, for a screen reader; never \"image of\".", required: true, type: { kind: "string" } },
      aspect: { description: "The frame's shape; the picture fills it.", type: { kind: "enum", values: ["landscape", "square", "portrait", "wide"], default: "landscape" } },
    },
  },
  Badge: {
    description: "A short label for a status or a category, such as \"Vegetarian\". neutral is a solid secondary badge: its fill and words use the theme's secondary and secondary-foreground unchanged in light and dark (badge.spec.json).",
    props: {
      text: { description: "One to three words.", required: true, type: { kind: "string" } },
      tone: { description: "neutral unless the label is a status.", type: { kind: "enum", values: TONES, default: "neutral" } },
    },
  },
  List: {
    description: "A list of short plain-text items, such as ingredients or steps.",
    props: {
      items: { description: "The items, in order.", required: true, type: { kind: "strings" } },
      ordered: { description: "true numbers the items, for steps that happen in order.", type: { kind: "boolean", default: false } },
    },
  },
  DescriptionList: {
    description: "Pairs of a term and its detail, such as \"Time\" and \"25 min\".",
    props: { items: { description: "The pairs, each { term, detail }.", required: true, type: { kind: "terms" } } },
  },
  Separator: {
    description: "A hairline between groups of content.",
    props: {},
  },
  Alert: {
    description: "A message the person should notice: a warning, an error, a success or information.",
    props: {
      title: { description: "One line saying what happened.", required: true, type: { kind: "string" } },
      text: { description: "What to do about it, if anything.", type: { kind: "string" } },
      tone: { description: "How serious it is.", type: { kind: "enum", values: ["info", "success", "warning", "danger"], default: "info" } },
    },
  },
  TextField: {
    description: "A field the person types an answer into. It starts with what the data model holds at value and writes their answer there; bind an ActionButton's input to the same path, and pressing it sends what they typed.",
    props: {
      label: { description: "What the field asks for, in a few words, such as \"Servings\".", required: true, type: { kind: "string" } },
      value: { description: "Where the answer goes, as a JSON pointer into the data model, such as /servings.", required: true, type: { kind: "path" } },
      hint: { description: "One line under the field saying what to enter, when the label isn't enough.", type: { kind: "string" } },
      type: { description: "text for words; number when the answer is a number, which the field writes as one.", type: { kind: "enum", values: ["text", "number"], default: "text" } },
      multiline: { description: "true for a longer answer over several lines, such as a note.", type: { kind: "boolean", default: false } },
    },
  },
  Checkbox: {
    description: "A yes-or-no choice the person ticks. It starts with what the data model holds at value and writes true or false there.",
    props: {
      label: { description: "The choice, said so that ticking it means yes, such as \"Make it vegetarian\".", required: true, type: { kind: "string" } },
      value: { description: "Where the answer goes, as a JSON pointer into the data model, such as /vegetarian.", required: true, type: { kind: "path" } },
      hint: { description: "One line under the choice, when the label isn't enough.", type: { kind: "string" } },
    },
  },
  Select: {
    description: "One choice from a short list. It starts with what the data model holds at value and writes the chosen option there, as text.",
    props: {
      label: { description: "What the person is choosing, in a few words, such as \"Oven\".", required: true, type: { kind: "string" } },
      value: { description: "Where the choice goes, as a JSON pointer into the data model, such as /oven.", required: true, type: { kind: "path" } },
      options: { description: "The choices, in order, as the person reads them.", required: true, type: { kind: "strings" } },
      hint: { description: "One line under the list, when the label isn't enough.", type: { kind: "string" } },
    },
  },
});

/** The components a person answers with: each writes to the data model at its `value`. */
const INPUT_COMPONENTS                    = Object.freeze(["TextField", "Checkbox", "Select"]);

const ACTION_BUTTON                = {
  description: "A button for one of the app's declared actions. Its label and what pressing it does come from the action, so you choose only the action, the input you prepared and its emphasis.",
  props: {
    action: { description: "The action's id.", required: true, type: { kind: "action" } },
    input: { description: "The input you prepared, by field name; a value may bind to the data model with {\"@path\"}, and one bound to a field the person fills in is read when they press. Never give input to a person-only action.", type: { kind: "input" } },
    emphasis: { description: "primary for the one main action on a surface; secondary for the rest.", type: { kind: "enum", values: ["primary", "secondary"], default: "secondary" } },
  },
};

/**
 * A button that changes what a surface shows, such as the next step or a look at the ingredients, and asks the app to
 * do nothing: pressing it sends one of the surface's own events to its Fluid program (src/fluid.mts), never an action,
 * so it needs no consent. It joins a catalog with a program (`fluidCatalog`), not HX's components, until Apple's tree
 * view draws it. Decision: docs/decisions/2026-12-14-ouro-fluid.md.
 */
const VIEW_BUTTON                = {
  description: "A button that changes what this surface shows, such as the next step or a look at the ingredients; it never asks the app to do anything.",
  props: {
    label: { description: "What pressing it shows, in a few words, such as \"Next step\".", required: true, type: { kind: "string" } },
    event: { description: "The surface's own event it sends, by name.", required: true, type: { kind: "string" } },
    value: { description: "What it sends with the event, such as the name of the item it picks.", type: { kind: "string" } },
    emphasis: { description: "primary for the one main control on a surface; secondary for the rest.", type: { kind: "enum", values: ["primary", "secondary"], default: "secondary" } },
    current: { description: "true when it stands for what the surface shows now, such as the item picked.", type: { kind: "boolean", default: false } },
  },
};

// ---------------------------------------------------------------------------------------------------------------
// The action and consent rules for a composed button
// ---------------------------------------------------------------------------------------------------------------

/** An action's consent class (src/actions.mts). */
                                                                         
/** What pressing an action's button does: run it, confirm then run it, or hand the person to the app's own screen. */
                                                  

const pressOf = (consent         )        => (consent === "person-only" ? "handoff" : consent === "consequential" ? "confirm" : "run");

/** The typed refusal every agent door answers a person-only action with (src/actions.mts `refusal`), as JSON. */
                          
                  
                 
                   
                  
                                                                                                           
                       
 

/** An action as the catalog carries it, for renderers that have only the catalog. */
                                
                   
               
                
                      
                                                                                                                                   
                   
                                                                                                                                                               
                                                                                                      
                                                 
 

/** What a renderer needs from a catalog, in any format: its id, its components and what each action's button does. */
                          
                    
                                            
                                         
 

/**
 * The components an agent's catalog may never hold: a dot in a name means a part of an app's own screens
 * (src/screen.mts), which a card could use to pretend to be the app. Whatever takes an agent's catalog checks it.
 */
function agentCatalogProblems(cat                             )                {
  return Object.keys(cat.components ?? {})
    .filter((name) => name.includes("."))
    .map((name) => ({ path: `/components/${name}`, message: `${name} is a screen part, not for an agent's catalog. Fix: remove it from the agent's catalog.` }));
}

/**
 * HX's components, plus ActionButton when the catalog has actions, plus the app's own `local` components. A catalog
 * can't widen or replace HX's specs: a local component has a name HX doesn't (`localComponentProblems`).
 */
const componentsFor = (actions                                         , local                                          = {})                                => ({
  ...COMPONENTS,
  ...(Object.keys(actions).length ? { ActionButton: ACTION_BUTTON } : {}),
  ...local,
});

const LOCAL_KINDS = ["string", "strings", "children", "enum", "boolean", "level", "terms"];

/**
 * Why an app's own components can't join its catalog, or an empty list when they can. A local component is data, a
 * name, a line for the agent and typed props; it draws with a renderer the app registers, so it can't hold an action,
 * an input or a data binding, which are what carry consent, and it can't take HX's name.
 */
function localComponentProblems(local         )           {
  if (!isObj(local)) return ["components is an object of { name: spec }."];
  const problems           = [];
  for (const [name, spec] of Object.entries(local)) {
    const at = `component ${name}`;
    if (!/^[A-Z][A-Za-z0-9]*$/.test(name)) problems.push(`${at}: a name starts with a capital letter and holds letters and digits.`);
    if (Object.hasOwn(COMPONENTS, name) || name === "ActionButton" || name === "ViewButton") problems.push(`${at}: ${name} is Ouro HX's. Fix: give your own component another name, such as App${name}.`);
    if (!isObj(spec) || typeof spec.description !== "string" || !spec.description || !isObj(spec.props)) {
      problems.push(`${at}: is { description, props }.`);
      continue;
    }
    for (const [key, prop] of Object.entries(spec.props)) {
      if (!/^[a-z][A-Za-z0-9]*$/.test(key) || key in Object.prototype) {
        problems.push(`${at}: prop ${key} starts with a lower-case letter, holds letters and digits, and isn't a built-in such as constructor or toString.`);
        continue;
      }
      const t = isObj(prop) && isObj(prop.type) ? prop.type : undefined;
      if (!isObj(prop) || typeof prop.description !== "string" || !t || typeof t.kind !== "string") problems.push(`${at}: prop ${key} is { description, type: { kind } }.`);
      else if (!LOCAL_KINDS.includes(t.kind)) problems.push(`${at}: prop ${key} is ${t.kind}; a local component's props are ${LOCAL_KINDS.join(", ")}.`);
      else if (t.kind === "enum" && !(Array.isArray(t.values) && t.values.length > 0 && t.values.every((v) => typeof v === "string") && t.values.includes(t.default          ))) problems.push(`${at}: prop ${key} is an enum with values and a default among them.`);
      else if ((t.kind === "boolean" && typeof t.default !== "boolean") || (t.kind === "level" && ![1, 2, 3].includes(t.default          ))) problems.push(`${at}: prop ${key} needs its default.`);
    }
  }
  return problems;
}

/** Why an agent can't press a button through the screen, whatever the format asked: agents use their own doors. */
function agentPressProblem(cat         , name         )                                         {
  const a = typeof name === "string" ? own(cat.actions, name) : undefined;
  if (a?.personOnly) return { message: a.personOnly.refusal.summary, refusal: a.personOnly.refusal };
  if (a) return { message: `${name} is an action, and agents run actions through their own tool (MCP ${name}), not through the person's screen.` };
  return { message: `This catalog has no functions an agent may call${typeof name === "string" ? `, so ${name} is not one` : ""}.` };
}

// ---------------------------------------------------------------------------------------------------------------
// The names a screen reader speaks and voice control listens for
// ---------------------------------------------------------------------------------------------------------------

// ---- Ouro HX's accessible-name rule (standard/hx/accessible-names.md). src/accessible-name.mts is its source, and
// ---- pnpm hx:names copies it into src/actions.mts, src/composed.mts, src/chat-choice.mts and src/ideas.mts byte for byte. Begin.

/** What can be wrong with an accessible name, in the order the rule checks it. */
                                                                                                                    

/** A machine id found in text: its kind, as Ouro check's `machine-id` rule names it, and the id. */
                            
                                          
             
 

// A line break, a tab or another control character: a name is read as one line.
const NAME_BREAK = /[\p{Cc}\p{Zl}\p{Zp}]/u;
// A letter or a number, in any script: something a screen reader reads as a word and a person can say.
const NAME_SAYABLE = /[\p{L}\p{N}]/u;
// Web's machine-id detectors (Ouro check's `machine-id` rule), with \w written out so every kit's regex engine reads them alike.
const NAME_GUID = /(?<![A-Za-z0-9_-])[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?![A-Za-z0-9_-])/i;
const NAME_HEX = /(?<![A-Za-z0-9_#])(?=[0-9a-f]*[0-9])(?=[0-9a-f]*[a-f])[0-9a-f]{7,}(?![A-Za-z0-9_])/i;
const NAME_TOKEN = /(?<![A-Za-z0-9_+/=-])[A-Za-z0-9+/_-]{20,}={0,2}(?![A-Za-z0-9_+/=-])/g;

/**
 * The first machine id in some text, or null (standard/hx/machine-ids.md): a GUID; a hex run of 7 or more characters
 * with a letter and a digit, such as a commit hash; or a token of 20 or more letters and digits that switches between
 * lowercase, uppercase and digits as a random string does. A colour (`#3b82f6`), a version, a path and a slug with a
 * word in it pass.
 */
function machineIdIn(text        )                   {
  const guid = NAME_GUID.exec(text);
  if (guid) return { kind: "a GUID", id: guid[0] };
  const hex = NAME_HEX.exec(text);
  if (hex) return { kind: "a hex id", id: hex[0] };
  for (const [t] of text.matchAll(NAME_TOKEN)) {
    if (!/[0-9]/.test(t) || !/[a-z]/.test(t) || !/[A-Z]/.test(t)) continue;
    if (t.includes("/") && !/[+=]/.test(t)) continue;
    if (/[-_]/.test(t) && t.split(/[-_]/).some((part) => /^[A-Za-z]{4,}$/.test(part))) continue;
    const kind = (c        ) => (/[0-9]/.test(c) ? 0 : /[a-z]/.test(c) ? 1 : /[A-Z]/.test(c) ? 2 : 3);
    let switches = 0;
    for (let i = 1; i < t.length; i++) if (kind(t.charAt(i)) !== kind(t.charAt(i - 1))) switches++;
    if (switches >= 6 && switches / t.length >= 0.3) return { kind: "a token", id: t };
  }
  return null;
}

/**
 * The words voice control listens for in some text, in order: W3C's label-in-name algorithm (ACT rule 2ee8b8), in the
 * order axe-core runs it, made to give the same words on every kit. A symbol (™, ©, an emoji) becomes a space first, so
 * it never turns into letters. Then the text is put in Unicode's NFKD form and lowercased, with ß read as ss, final ς
 * as σ and dotless ı as i, as axe-core's case folding reads them; words in round brackets are left out, as people don't
 * usually say them; and combining marks are dropped, so an accent, a point or a vowel sign doesn't change a word. A run
 * of letters that have case, and digits, is a word. A letter of a script without case (Chinese, Japanese, Thai, Hebrew,
 * Arabic) is a word by itself, since such a script may not put spaces between words, and anything else (a space, a
 * hyphen, an apostrophe) ends a word.
 */
function nameWords(text        )           {
  let folded = text.replace(/\p{S}/gu, " ").normalize("NFKD").toLowerCase();
  folded = folded.replace(/\u00df/g, "ss").replace(/\u03c2/g, "\u03c3").replace(/\u0131/g, "i");
  for (let before = ""; before !== folded; ) [before, folded] = [folded, folded.replace(/\([^()]*\)/g, " ")];
  const words           = [];
  let word = "";
  for (const c of folded.replace(/\p{M}/gu, "")) {
    if (/[\p{Lu}\p{Ll}\p{Lt}\p{N}]/u.test(c)) word += c;
    else {
      if (word) words.push(word);
      word = "";
      if (/[\p{Lm}\p{Lo}]/u.test(c)) words.push(c);
    }
  }
  if (word) words.push(word);
  return words;
}

/** Whether `want` appears in `have` as a run of whole words, in its order; nothing to want is always there. */
function nameIncludes(have                   , want                   )          {
  for (let i = 0; i + want.length <= have.length; i++) if (want.every((w, j) => have[i + j] === w)) return true;
  return false;
}

/**
 * Every way a name breaks the rule, in order; empty when it is well formed. `visible` is the words the control shows,
 * when it shows any: the name includes them, in their order, so a person using voice control can say what they see.
 * An empty name has only that problem.
 */
function nameProblems(name         , visible         )                {
  if (typeof name !== "string" || name.trim() === "") return ["empty"];
  const problems                = [];
  if (NAME_BREAK.test(name)) problems.push("not-one-line");
  if (!NAME_SAYABLE.test(name)) problems.push("no-letter-or-number");
  if (machineIdIn(name)) problems.push("machine-id");
  if (visible !== undefined && !nameIncludes(nameWords(name), nameWords(visible))) problems.push("visible-words-missing");
  return problems;
}

/**
 * What is wrong with a name, as sentences a developer reads, each with its fix; undefined when it is well formed. It
 * reads after the name's own field: `label is empty, so a screen reader says only what kind of thing it is. Fix: …`.
 */
function nameFault(name         , visible         )                     {
  const said = nameProblems(name, visible).map((p) => {
    if (p === "empty") return "is empty, so a screen reader says only what kind of thing it is. Fix: the words a person sees on it, or a few words saying what it does.";
    if (p === "not-one-line") return "breaks the line or holds a tab or another control character. Fix: one line of plain words.";
    if (p === "no-letter-or-number") return "holds no letter or number, so a screen reader reads out symbols and a person using voice control has nothing to say. Fix: words, such as \"Close\" for ×.";
    if (p === "machine-id") {
      const found = machineIdIn(String(name));
      return `holds ${found?.kind ?? "a machine id"}, ${JSON.stringify(found?.id ?? "")}, which no person can read or say (standard/hx/machine-ids.md). Fix: the thing's name, a title or plain words; keep the id in code.`;
    }
    return `leaves out ${JSON.stringify(visible)}, the words it shows, so voice control can't find it by what a person sees. Fix: include those words in their order, best at the start.`;
  });
  return said.length ? said.map((s, i) => (i ? `It also ${s}` : s)).join(" ") : undefined;
}

// ---- End of Ouro HX's accessible-name rule.

// ---------------------------------------------------------------------------------------------------------------
// The tree every renderer draws
// ---------------------------------------------------------------------------------------------------------------

/** A value bound to the data model: `{ "@path": "/servings" }`. In a tree, the path is absolute. */
const isBinding = (v         )                           => isObj(v) && typeof v["@path"] === "string" && Object.keys(v).length === 1;

/** A pointer segment that would reach an object's prototype instead of the data: never followed or written. */
const UNSAFE_KEYS = new Set(["__proto__", "constructor", "prototype"]);
const segments = (pointer        ) => pointer.replace(/^\//, "").split("/").map((k) => k.replace(/~1/g, "/").replace(/~0/g, "~"));

/** Whether no segment of a pointer, absolute or relative, names an object's prototype (ouro-ui-core#91). */
const isSafePointer = (pointer        )          => !segments(pointer).some((k) => UNSAFE_KEYS.has(k));

/** Whether a pointer stays in the data: absolute, and safe. */
const isDataPointer = (pointer        )          => pointer.startsWith("/") && isSafePointer(pointer);

/** Reads a JSON pointer (RFC 6901). A missing value is undefined, and so is anything the data doesn't itself hold. */
function getPointer(data      , pointer        )                   {
  if (pointer === "" || pointer === "/") return data;
  let cur                   = data;
  for (const raw of pointer.replace(/^\//, "").split("/")) {
    const key = raw.replace(/~1/g, "/").replace(/~0/g, "~");
    if (Array.isArray(cur)) cur = /^\d+$/.test(key) ? cur[Number(key)] : undefined;
    else if (cur && typeof cur === "object") cur = Object.hasOwn(cur, key) ? (cur       )[key] : undefined;
    else return undefined;
    if (cur === undefined) return undefined;
  }
  return cur;
}

/**
 * Writes a JSON pointer, creating objects on the way; null deletes. It returns a copy and leaves `data` as it was. A
 * pointer with a segment that names an object's prototype writes nothing.
 */
function setPointer(data      , pointer        , value      )       {
  if (pointer === "" || pointer === "/") return value === null ? {} : value;
  const keys = segments(pointer);
  if (keys.some((k) => UNSAFE_KEYS.has(k))) return data;
  const root       = data && typeof data === "object" ? structuredClone(data) : {};
  let cur = root                ;
  keys.forEach((k, i) => {
    const last = i === keys.length - 1;
    const container = cur                ;
    const index = Array.isArray(cur) && /^\d+$/.test(k) ? Number(k) : k;
    if (last) {
      if (value === null) {
        if (Array.isArray(cur) && typeof index === "number") cur.splice(index, 1);
        else delete (cur       )[k];
      } else (container                                            )[index] = value;
      return;
    }
    const next = Object.hasOwn(container, index) ? (container                                            )[index] : undefined;
    if (!next || typeof next !== "object") (container                                            )[index] = {};
    cur = (container                                            )[index]       ;
  });
  return root;
}

/** A value as text: numbers and booleans as written, null and missing as "", others as JSON (A2UI's conversion too). */
function asText(v                  )         {
  if (v === undefined || v === null) return "";
  if (typeof v === "string") return v;
  if (typeof v === "number" || typeof v === "boolean") return String(v);
  return JSON.stringify(v);
}

/** The input fields a confirm sheet has a row for, in order: each prepared one, less a name that stands in for an id. */
function confirmKeys(a               , input     )           {
  const names = new Set(Object.entries(a.input).filter(([k, f]) => Object.hasOwn(input, k) && f.shownAs !== undefined && Object.hasOwn(a.input, f.shownAs)).map(([, f]) => f.shownAs ));
  return Object.keys(a.input).filter((k) => Object.hasOwn(input, k) && !names.has(k));
}

/**
 * The rows of a confirm sheet: each prepared input with the person's label. An id shows its name (the app's resolver,
 * else the sibling `shownAs` names, else the value itself), with the id as `raw` when the name replaced it; a name
 * field that stands in for an id has no row of its own. Only an id field (one with `shownAs`) shows a name; every
 * other row shows exactly what will be sent.
 */
function confirmFields(action        , a               , input     , options                )                                                                  {
  return confirmKeys(a, input)
    .map((k) => [k, a.input[k] ]         )
    .map(([k, f]) => {
      // The person's own answer, read when they press (resolveButton): it shows as they wrote it.
      const bound = input[k];
      if (isBinding(bound)) return { label: f.label, value: "", bind: bound["@path"] };
      const raw = asText(input[k]);
      const sibling = f.shownAs !== undefined ? own(input, f.shownAs) : undefined;
      const prepared = typeof sibling === "string" && sibling.trim() !== "" ? sibling.trim() : undefined;
      // Only an id field (one with shownAs) shows a name; every other row shows exactly what will be sent.
      const value = (f.shownAs !== undefined ? (options.label?.({ action, field: k, value: raw, input }) ?? prepared) : undefined) ?? raw;
      return value === raw ? { label: f.label, value } : { label: f.label, value, raw };
    });
}

/** What a resolver is asked to name: one prepared input of a button that confirms. */
                               
                 
                
                                             
                
                                            
             
 

                                 
     
                                                                                                                          
                                                                                                                       
                                                                                                                     
                                                                         
     
                                                        
 

/**
 * A node of the composed tree: the component, its props with every value resolved and every default filled, and its
 * children. An adapter produces it; every renderer draws exactly it. An ActionButton's label, consent, press, confirm
 * sheet and handoff come from the catalog (`actionButtonProps`), never from the format.
 */
                               
                                                                                                
             
                    
             
                           
 

/** The props of an ActionButton for an action and the input an agent prepared: everything else comes from the catalog. */
function actionButtonProps(cat         , action        , prepared     , options                 = {})      {
  const a = cat.actions[action] ;
  const input      = a.personOnly ? {} : prepared;
  const props      = { action, label: a.label, consent: a.consent, press: a.press, input };
  if (a.press === "confirm") props.confirm = { title: a.label, description: a.confirm ?? a.description, fields: confirmFields(action, a, input, options) };
  if (a.personOnly) props.handoff = a.personOnly.how;
  return props;
}

/** A problem in a composed tree: a JSON pointer into it, and one sentence; the typed refusal when one applies. */
                              
               
                  
                    
 

/** A JSON object (not null, not an array). The A2UI adapter uses it too, so the modules declare no name twice. */
const isObj = (v         )                               => typeof v === "object" && v !== null && !Array.isArray(v);

/**
 * A catalog entry by a name a sender chose, only when the catalog itself has it: `constructor` or `toString` is never a
 * component, an action or an input field (ouro-ui-core#91).
 */
const own =     (record                             , key        )                => (Object.hasOwn(record, key) ? record[key] : undefined);
const BUTTON_PROPS = ["action", "label", "consent", "press", "input", "confirm", "handoff", "emphasis", "@label"];
/** The prop holding the words each component shows as its own, which an `@label` naming it must include (WCAG 2.5.3). */
const SHOWN_WORDS                                   = Object.freeze({ ActionButton: "label", ViewButton: "label", TextField: "label", Checkbox: "label", Select: "label", Heading: "text", Text: "text", Badge: "text", Alert: "title" });
/** The prop that names each control and picture when no `@label` does: what a screen reader speaks for it. */
const NAMED_BY                                   = Object.freeze({ ActionButton: "label", ViewButton: "label", TextField: "label", Checkbox: "label", Select: "label", Image: "description" });

/**
 * A node's names against Ouro HX's accessible-name rule (`name.well-formed`): its `@label`, which includes the words the
 * node shows, so a person using voice control can say what they see; else the prop that names a control or a picture;
 * and each of a Select's options, which a person picks by its name.
 */
function nodeNameProblems(problems               , component        , props                         , at        )       {
  const check = (key        , what        , value         , visible         ) => {
    const fault = nameFault(value, visible);
    if (fault) problems.push({ path: `${at}/props/${key}`, message: `${what} ${fault}` });
  };
  const shown = own(SHOWN_WORDS, component);
  const visible = shown === undefined ? undefined : props[shown];
  if (typeof props["@label"] === "string") check("@label", "@label", props["@label"], typeof visible === "string" ? visible : undefined);
  else {
    const key = own(NAMED_BY, component);
    if (key !== undefined && typeof props[key] === "string") check(key, key, props[key]);
  }
  if (component === "Select" && Array.isArray(props.options)) props.options.forEach((o, i) => typeof o === "string" && check(`options/${i}`, `option ${i + 1}`, o));
}

function checkProp(problems               , key        , p      , v         , at        )       {
  const t = p.type;
  const bad = (expected        ) => problems.push({ path: at, message: `${key} is ${expected}, got ${JSON.stringify(v)}.` });
  switch (t.kind) {
    case "string":
      if (typeof v !== "string") bad("text");
      break;
    case "strings":
      if (!Array.isArray(v) || !v.every((s) => typeof s === "string")) bad("a list of text");
      break;
    case "boolean":
      if (typeof v !== "boolean") bad("true or false");
      break;
    case "enum":
      if (typeof v !== "string" || !t.values.includes(v)) bad(`one of ${t.values.join(", ")}`);
      break;
    case "level":
      if (v !== 1 && v !== 2 && v !== 3) bad("1, 2 or 3");
      break;
    case "path":
      if (typeof v !== "string" || !isDataPointer(v)) bad("a JSON pointer into the data model, such as /servings");
      else {
        // The renderer writes the person's answer there (text, a number, true or false), so it is held to the same depth.
        const deep = writeTooNested(v, null, at, at);
        if (deep) problems.push(deep);
      }
      break;
    case "terms":
      if (!Array.isArray(v) || !v.every((it) => isObj(it) && typeof it.term === "string" && typeof it.detail === "string" && Object.keys(it).length === 2)) bad("a list of { term, detail } text");
      break;
    case "children":
    case "action":
    case "input":
      break;
  }
}

/**
 * A confirm sheet's rows against the rows the catalog gives for the prepared input: the same fields, in order, with the
 * catalog's labels, and each row showing what will be sent (its `raw`, or its `value` when it has none) or, for a bound
 * input, the same binding. Only the words shown for an id may differ, since the app's own resolver names it.
 */
function confirmRowProblems(problems               , id        , a               , input     , rows           , at        )       {
  const expected = confirmFields(id, a, input, {});
  const keys = confirmKeys(a, input);
  const bad = () => problems.push({ path: at, message: `${id}'s confirm sheet shows a row for each prepared input, with its label and the value that will be sent; the catalog's rows are ${JSON.stringify(expected)}.` });
  if (rows.length !== expected.length) return void bad();
  rows.forEach((row, i) => {
    const want = expected[i] ;
    if (!isObj(row) || row.label !== want.label) return void bad();
    if (want.bind !== undefined) {
      if (row.bind !== want.bind || row.raw !== undefined) bad();
    } else if (row.bind !== undefined || typeof row.value !== "string") bad();
    // An id field may show a name, with the id beside it; any other row shows exactly what will be sent.
    else if (a.input[keys[i] ] .shownAs !== undefined ? (row.raw ?? row.value) !== (want.raw ?? want.value) : row.value !== want.value || row.raw !== undefined) bad();
  });
}

/**
 * How many lists and objects deep a value core's validators read may nest (ouro-ui-core#205). It is counted from the
 * value a validator is given (a stream, a tree or an update), which is one deep when it is a list or an object, and a
 * value that holds itself nests without end. Each validator checks it first, without recursion, so none of its walks
 * that recurse can exhaust the stack. A value written into the data model counts one level more for each segment of
 * its pointer, so nothing a validator accepts leaves the data model deeper either. Every kit refuses past it with the
 * same words once it adopts it (ourostack/ouro-ui-windows#102, ourostack/ouro-ui-android#109,
 * ourostack/ouro-ui-apple#316); its JSON reader must read deeper than this, so that its validator does the refusing.
 */
const MAX_NESTING = 256;

/**
 * Where a value first nests more than MAX_NESTING lists and objects deep, in the order JSON.stringify writes it, or
 * undefined. `above` is how many lists and objects the value sits inside. The walk keeps its own stack, so a value of
 * any depth gets an answer, and a list or object inside itself is too deep where it first holds itself.
 */
function tooNestedAt(value         , at = "", above = 0)                     {
  const open = new Set        ();
  const stack                                                                                = [];
  const enter = (v         , p        )                     => {
    if (typeof v !== "object" || v === null) return undefined;
    if (above + stack.length >= MAX_NESTING || open.has(v)) return p;
    open.add(v);
    stack.push({ node: v                           , keys: Object.keys(v), next: 0, at: p });
    return undefined;
  };
  let found = enter(value, at);
  while (found === undefined && stack.length) {
    const top = stack[stack.length - 1] ;
    const key = top.keys[top.next++];
    if (key === undefined) {
      open.delete(top.node);
      stack.pop();
    } else found = enter(top.node[key], `${top.at}/${key.replace(/~/g, "~0").replace(/\//g, "~1")}`);
  }
  return found;
}

/** The problem every validator gives where a value nests past MAX_NESTING, in the words every kit shares. */
const tooNested = (path        )              => ({ path, message: `This value is more than ${MAX_NESTING} lists and objects deep; nest less.` });

/**
 * The problem with writing `value` at `pointer` when it would leave the data model nested past MAX_NESTING, or undefined.
 * setPointer puts the value inside one list or object per segment, making each the data lacks, even to delete. A
 * pointer that alone goes past the limit is refused at `pointerAt`; otherwise the value is, where it first goes past.
 */
function writeTooNested(pointer        , value         , pointerAt        , valueAt        )                          {
  const depth = pointer === "" || pointer === "/" ? 0 : segments(pointer).length;
  if (depth > MAX_NESTING) return { path: pointerAt, message: `This pointer goes more than ${MAX_NESTING} lists and objects deep; nest less.` };
  const at = tooNestedAt(value, valueAt, depth);
  return at === undefined ? undefined : tooNested(at);
}

/**
 * Every problem in a composed tree against a catalog: each component is the catalog's, each prop is resolved and of its
 * kind, each name is well formed (Ouro HX's accessible-name rule), and each ActionButton is exactly what the catalog
 * says its action's button is, so no adapter and no sender can relabel a button or loosen its consent. A tree nested
 * past MAX_NESTING has that one problem. An empty list means it renders.
 */
function validateTree(cat         , node         , path = "")                {
  // Checked first, without recursion, so the walk below can't exhaust the stack.
  const nested = tooNestedAt(node, path);
  if (nested !== undefined) return [tooNested(nested)];
  const problems                = [];
  const visit = (n         , at        )       => {
    if (!isObj(n) || typeof n.id !== "string" || typeof n.component !== "string" || !isObj(n.props) || !Array.isArray(n.children)) {
      problems.push({ path: at, message: "A node is { id, component, props, children }." });
      return;
    }
    const spec = own(cat.components, n.component);
    if (!spec) {
      problems.push({ path: `${at}/component`, message: `${JSON.stringify(n.component)} is not in this catalog; use one of ${Object.keys(cat.components).join(", ")}.` });
      return;
    }
    const props = n.props;
    const allowed = n.component === "ActionButton" ? BUTTON_PROPS : [...Object.keys(spec.props).filter((k) => spec.props[k] .type.kind !== "children"), "@label"];
    for (const key of Object.keys(props)) if (!allowed.includes(key)) problems.push({ path: `${at}/props/${key}`, message: `${n.component} has no ${key}.` });
    if (props["@label"] !== undefined && typeof props["@label"] !== "string") problems.push({ path: `${at}/props/@label`, message: "@label is text." });
    for (const [key, p] of Object.entries(spec.props)) {
      if (p.type.kind === "children" || p.type.kind === "action" || p.type.kind === "input") continue;
      const v = props[key];
      if (v === undefined) {
        if (p.required) problems.push({ path: `${at}/props/${key}`, message: `${n.component} needs ${key}: ${p.description}` });
        continue;
      }
      checkProp(problems, key, p, v, `${at}/props/${key}`);
    }
    nodeNameProblems(problems, n.component, props, at);
    if (n.component === "ActionButton") {
      const id = props.action;
      const a = typeof id === "string" ? own(cat.actions, id) : undefined;
      if (!a || typeof id !== "string") problems.push({ path: `${at}/props/action`, message: `${JSON.stringify(id)} is not one of the app's actions: ${Object.keys(cat.actions).join(", ")}.` });
      else {
        const input = props.input;
        // A field the input only inherits is in no row and passes no check here, yet the app's handler reads it like
        // its own (ouro-ui-core#90); a value JSON drops or changes reaches the app as something else.
        const notJson = isObj(input) ? nonJsonAt(input, `${at}/props/input`, new Set()) : undefined;
        if (!isObj(input)) problems.push({ path: `${at}/props/input`, message: "input is an object of field values." });
        else if (a.personOnly && Object.keys(input).length) problems.push({ path: `${at}/props/input`, message: a.personOnly.refusal.summary, refusal: a.personOnly.refusal });
        else if (notJson !== undefined) problems.push({ path: notJson, message: "input is JSON: text, finite numbers, true, false, null, lists and plain objects, so no field reaches the app unchecked." });
        else {
          for (const [k, v] of Object.entries(input)) {
            // A field the catalog doesn't carry would be sent without a row on the confirm sheet.
            if (own(a.input, k) === undefined) problems.push({ path: `${at}/props/input/${k}`, message: `${id} has no input ${k}; its fields are ${Object.keys(a.input).join(", ") || "none"}.` });
            if (isObj(v) && "@path" in v && !(isBinding(v) && isDataPointer(v["@path"]))) problems.push({ path: `${at}/props/input/${k}`, message: `${k} is a value, or {"@path": "/..."} bound to the data model.` });
          }
          const expected = actionButtonProps(cat, id, input       );
          for (const key of ["label", "consent", "press", "handoff"]) {
            if (JSON.stringify(props[key]) !== JSON.stringify(expected[key])) problems.push({ path: `${at}/props/${key}`, message: `${id}'s ${key} is the catalog's ${JSON.stringify(expected[key] ?? null)}, never the sender's.` });
          }
          if (a.press === "confirm") {
            const c = props.confirm;
            if (!isObj(c) || c.title !== a.label || c.description !== (a.confirm ?? a.description) || !Array.isArray(c.fields)) problems.push({ path: `${at}/props/confirm`, message: `${id} confirms, with the catalog's title and description and a row per prepared input.` });
            else confirmRowProblems(problems, id, a, input       , c.fields, `${at}/props/confirm/fields`);
          } else if (props.confirm !== undefined) problems.push({ path: `${at}/props/confirm`, message: `${id} doesn't confirm; only a consequential action does.` });
        }
      }
    }
    if (spec.props.children === undefined && n.children.length) problems.push({ path: `${at}/children`, message: `${n.component} has no children.` });
    n.children.forEach((c, i) => visit(c, `${at}/children/${i}`));
  };
  visit(node, path);
  return problems;
}

/**
 * How a person's press reached a button: a pointer, the keyboard or assistive technology. The action model's
 * PRESS_ORIGINS (src/actions.mts), copied, since this file imports nothing. It is for the press's record, never for
 * what runs, and it is a hint, not proof that a person pressed: a program can send any of them.
 */
const PRESS_ORIGINS = Object.freeze(["pointer", "keyboard", "assistive-technology"]         );
                                                         

/** What a press asks the app to do, in any format: the action, the prepared input, and that the person pressed it. */
                              
                 
             
                   
                                                   
                
               
                   
                                                                                                                                                                                                                   
                       
 

/**
 * A button as it stands when the person presses it: each input bound to the data model (`{"@path"}`) replaced by what
 * `data` holds there now (null when nothing), and each bound row of its confirm sheet showing that value. A renderer
 * calls it with its current data before it shows the confirm sheet or presses.
 */
function resolveButton(button              , data      )               {
  const p = button.props;
  if (!isObj(p.input) || !Object.values(p.input).some(isBinding)) return button;
  const input      = Object.fromEntries(Object.entries(p.input).map(([k, v]) => [k, isBinding(v) ? (getPointer(data, v["@path"]) ?? null) : v]));
  const props      = { ...p, input };
  if (isObj(p.confirm) && Array.isArray(p.confirm.fields)) {
    const fields = p.confirm.fields.map((row) => (isObj(row) && typeof row.bind === "string" ? { label: row.label        , value: asText(getPointer(data, row.bind)) } : row));
    props.confirm = { ...p.confirm, fields };
  }
  return { ...button, props };
}

/**
 * What pressing a composed button asks the app to do (after confirming, for a consequential one). A person-only button
 * never asks: it hands the person to the app's own screen. An adapter wraps it in its format's message. With `data`,
 * an input bound to a field the person filled in is read from it (resolveButton). With `origin`, the press says how it
 * arrived; every origin sends the same action and input. A confirmed press passes the origin of the press on the confirm
 * sheet's button.
 */
function personPress(button              , confirmed          , data       , origin              )              {
  const p = (data === undefined ? button : resolveButton(button, data)).props;
  if (p.press === "handoff") throw new Error(`${String(p.action)} is person-only; its button hands the person to the app, so it sends no action.`);
  if (p.press === "confirm" && confirmed !== true) throw new Error(`${String(p.action)} is consequential; send its action only after the person confirms.`);
  if (origin !== undefined && !(PRESS_ORIGINS                      ).includes(origin)) throw new Error(`${String(p.action)}: origin ${JSON.stringify(origin)} is not how a press arrives. Fix: one of ${PRESS_ORIGINS.join(", ")}, or leave it out.`);
  return { action: p.action          , input: p.input       , consent: p.consent           , label: p.label          , by: "person", ...(p.press === "confirm" ? { confirmed: true          } : {}), ...(origin === undefined ? {} : { origin }) };
}

// ---------------------------------------------------------------------------------------------------------------
// Updating a tree a renderer already draws
// ---------------------------------------------------------------------------------------------------------------

/**
 * A change to a tree a renderer already draws, so an agent sends what changed instead of the whole tree (A2UI's
 * `updateComponents` and `updateDataModel`). Each of `nodes` replaces the tree's one node with its id, children and all.
 * Each of `data` sets the value at its JSON pointer in the data model, and null deletes it (`setPointer`); `/` is the
 * whole data model. Nodes apply in order, each to the tree the ones before it left, then data, in order.
 */
                             
                         
                                         
 

/**
 * Every problem in an update that needs no tree: its shape, each node against the catalog (`validateTree`, at
 * `/nodes/<i>`) and each data path, which is absolute and never names an object's prototype (`isDataPointer`). An update
 * nested past MAX_NESTING has that one problem, and so does a write that would leave the data model nested past it. A
 * sender checks this; `applyTreeUpdate` checks it too, then the ids and the tree it gives.
 */
function treeUpdateProblems(cat         , update         )                {
  const catalogProblems = agentCatalogProblems(cat);
  if (catalogProblems.length) return catalogProblems;
  const shape = "An update is { nodes?, data? }: nodes replace the tree's nodes by id, and data sets values by JSON pointer.";
  if (!isObj(update)) return [{ path: "", message: shape }];
  // Checked first, without recursion, so the walks below can't exhaust the stack.
  const nested = tooNestedAt(update);
  if (nested !== undefined) return [tooNested(nested)];
  const notJson = nonJsonAt(update, "", new Set());
  if (notJson !== undefined) return [{ path: notJson, message: "An update is JSON: text, finite numbers, true, false, null, lists and objects." }];
  const problems                = [];
  for (const key of Object.keys(update)) if (key !== "nodes" && key !== "data") problems.push({ path: `/${key}`, message: `An update has no ${key}. ${shape}` });
  const { nodes, data } = update;
  if (nodes !== undefined) {
    if (!Array.isArray(nodes)) problems.push({ path: "/nodes", message: "nodes is a list of nodes, each replacing the tree's node with its id." });
    else nodes.forEach((n, i) => problems.push(...validateTree(cat, n, `/nodes/${i}`)));
  }
  if (data !== undefined) {
    if (!Array.isArray(data)) problems.push({ path: "/data", message: "data is a list of { path, value }, each setting the data model at a JSON pointer." });
    else
      data.forEach((d, i) => {
        if (!isObj(d) || !("value" in d) || d.value === undefined || Object.keys(d).some((k) => k !== "path" && k !== "value")) problems.push({ path: `/data/${i}`, message: "A data entry is { path, value }: value is JSON, and null deletes." });
        else if (typeof d.path !== "string" || !isDataPointer(d.path)) problems.push({ path: `/data/${i}/path`, message: "path is a JSON pointer into the data model, such as /servings, and never names __proto__, constructor or prototype." });
        else {
          const deep = writeTooNested(d.path, d.value, `/data/${i}/path`, `/data/${i}/value`);
          if (deep) problems.push(deep);
        }
      });
  }
  return problems;
}

/** Where a value first stops being JSON (as JSON.stringify would lose or change it), or undefined when it is JSON. */
function nonJsonAt(v         , at        , seen             )                     {
  if (v === null || typeof v === "string" || typeof v === "boolean") return undefined;
  if (typeof v === "number") return Number.isFinite(v) ? undefined : at;
  if (typeof v !== "object" || seen.has(v) || (!Array.isArray(v) && Object.getPrototypeOf(v) !== Object.prototype && Object.getPrototypeOf(v) !== null)) return at;
  seen.add(v);
  const entries                      = Array.isArray(v) ? Array.from(v, (x, i) => [String(i), x]) : Object.entries(v);
  for (const [k, x] of entries) {
    const found = nonJsonAt(x, `${at}/${k.replace(/~/g, "~0").replace(/\//g, "~1")}`, seen);
    if (found !== undefined) return found;
  }
  seen.delete(v);
  return undefined;
}

/** Why setting `pointer` in `data` would not give JSON: a list is written only at an index from 0 to its length. */
function listIndexProblem(data      , pointer        )                     {
  let cur                   = data;
  for (const k of segments(pointer)) {
    if (Array.isArray(cur)) {
      if (!/^\d+$/.test(k) || Number(k) > cur.length) return `${pointer} names ${JSON.stringify(k)} in a list of ${cur.length}; in a list, a segment is an index from 0 to ${cur.length}.`;
      cur = cur[Number(k)];
    } else if (isObj(cur)) cur = Object.hasOwn(cur, k) ? cur[k] : undefined;
    else return undefined;
  }
  return undefined;
}

const countId = (n              , id        )         => (n.id === id ? 1 : 0) + n.children.reduce((sum, c) => sum + countId(c, id), 0);
const replaceNode = (n              , by              )               => (n.id === by.id ? by : { ...n, children: n.children.map((c) => replaceNode(c, by)) });

/**
 * A tree and its data model after an update (`TreeUpdate`), or every problem and no change: never a tree partly
 * updated. A node's id must name exactly one node of the tree: an id the tree lacks is a problem, never ignored, and so
 * is one a template's instances share (replace the node that holds them). The result passes `validateTree`, so an
 * update can't relabel a button or loosen its consent any more than a whole tree can. Problem paths point into the
 * update, or into the tree when the tree given is itself invalid. It changes neither input, and the result shares no
 * object with them.
 */
function applyTreeUpdate(cat         , tree              , data                  , update         )                                                                               {
  const shape = treeUpdateProblems(cat, update);
  if (shape.length) return { problems: shape };
  const given = validateTree(cat, tree);
  if (given.length) return { problems: given };
  const u = update              ;
  const problems                = [];
  let next = structuredClone(tree);
  (u.nodes ?? []).forEach((n, i) => {
    const found = countId(next, n.id);
    if (found === 0) problems.push({ path: `/nodes/${i}/id`, message: `${JSON.stringify(n.id)} is not in the tree; replace a node it has, or the node that should hold this one.` });
    else if (found > 1) problems.push({ path: `/nodes/${i}/id`, message: `${JSON.stringify(n.id)} names ${found} nodes, a template's instances; replace the node that holds them, by its own id.` });
    else next = replaceNode(next, structuredClone(n));
  });
  let model                   = data === undefined ? undefined : structuredClone(data);
  (u.data ?? []).forEach((d, i) => {
    const base       = model ?? {};
    const index = listIndexProblem(base, d.path);
    if (index) return void problems.push({ path: `/data/${i}/path`, message: index });
    const written = setPointer(base, d.path, structuredClone(d.value));
    if (!isObj(written)) return void problems.push({ path: `/data/${i}/value`, message: "The data model is an object; set / only to an object." });
    model = written;
  });
  if (problems.length) return { problems };
  const invalid = validateTree(cat, next);
  return invalid.length ? { problems: invalid } : { tree: next, data: model };
}

const MCP_APP_MIME = "text/html;profile=mcp-app";

// MCP_APP_MIME above is MCP Apps' content type for an HTML view (SEP-1865). (No comment goes before the first
// statement: shadcn's CLI drops it when web's registry installs this file.)
//
// The MCP Apps adapter for Ouro's composed UI (src/composed.mts): the `ui://` resource a server lists for its HX view,
// the tool `_meta` that links a tool to it, and a tool result that carries Ouro's composed tree or an update to it.
// MCP Apps is the transport, not the format: a result may carry the tree itself (`structuredContent.ouro`, here), an
// update to the tree the view already draws (`structuredContent.ouro.update`, here) or an A2UI stream
// (`structuredContent.a2ui`, a2ui.mts's `mcpAppToolResult`), and web's view draws each. Decisions:
// docs/decisions/2026-11-14-composed-ui-own-tree.md, docs/decisions/2026-11-18-composed-tree-updates.md.
//
// It imports only composed.mts. Apps vendor it from a release as `ouro-mcp-app.mts`, beside `ouro-composed.mts`.


/** The `ui://` resource a server lists and serves for its HX view (the HTML web's `mcp-app` kit builds). */
function mcpAppResource(args                                                                   ) {
  if (!args.uri.startsWith("ui://")) throw new Error(`MCP Apps resources use ui://, got ${args.uri}. Fix: such as ui://spoonjoy/hx.`);
  return {
    listing: { uri: args.uri, name: args.name, ...(args.description ? { description: args.description } : {}), mimeType: MCP_APP_MIME },
    contents: { uri: args.uri, mimeType: MCP_APP_MIME, text: args.html },
  };
}

/** The `_meta` that links a tool to the view, so hosts render its results with HX. */
const mcpAppToolMeta = (uri        ) => ({ ui: { resourceUri: uri } });

/**
 * A tool result carrying Ouro's composed tree: `content` is the text an agent and a text-only host read, and
 * `structuredContent.ouro` the tree the view draws, with `data`, the data model its fields start from, when it has one. Throws, with the problems, when the tree doesn't validate against the
 * catalog or the data nests past MAX_NESTING; the view validates the tree again against the catalog it was built with.
 */
function mcpAppTreeResult(args                                                                    ) {
  // The data is held to the depth every write to it is, so applying an update to it can't exhaust the stack (#205).
  const deep = args.data === undefined ? undefined : tooNestedAt(args.data, "/data");
  const problems = [...agentCatalogProblems(args.catalog), ...validateTree(args.catalog, args.tree), ...(deep === undefined ? [] : [tooNested(deep)])];
  if (problems.length) throw new Error(`the composed tree doesn't validate: ${problems.map((p) => `${p.path} ${p.message}`).join("; ")}`);
  return {
    content: [{ type: "text"         , text: args.text }],
    structuredContent: { ouro: { version: COMPOSED_VERSION, catalogId: args.catalog.catalogId, tree: args.tree                   , ...(args.data ? { data: args.data } : {}) } },
  };
}

/**
 * A tool result carrying an update to the tree the view already draws (`TreeUpdate`), in `structuredContent.ouro.update`:
 * the nodes it replaces by id and the data it sets by JSON pointer, so the agent resends only what changed. Throws, with
 * the problems, when the update's shape, a node or a data path doesn't validate; the view applies it with
 * `applyTreeUpdate`, which also checks each id against the tree it draws and validates the tree it gives.
 */
function mcpAppTreeUpdateResult(args                                                        ) {
  const problems = treeUpdateProblems(args.catalog, args.update);
  if (problems.length) throw new Error(`the tree update doesn't validate: ${problems.map((p) => `${p.path} ${p.message}`).join("; ")}`);
  return {
    content: [{ type: "text"         , text: args.text }],
    structuredContent: { ouro: { version: COMPOSED_VERSION, catalogId: args.catalog.catalogId, update: args.update                    } },
  };
}

const A2UI_VERSION = "1.0";

// A2UI_VERSION above is A2UI's protocol version these catalogs target. (No comment goes before the first statement:
// shadcn's CLI drops it when web's registry installs this file.)
//
// The A2UI v1.0 adapter for Ouro's composed UI (src/composed.mts): it reads an A2UI catalog into Ouro's, validates an A2UI
// message stream, resolves it into Ouro's composed tree, and wraps a press in A2UI's action message. Everything that is
// not A2UI's (the components, the consent rules, the tree) is composed.mts's, so dropping A2UI drops this file and
// nothing else. Decisions: docs/decisions/2026-11-14-composed-ui-own-tree.md, 2026-11-13-a2ui-catalog.md. Guide:
// docs/guides/a2ui.md.
//
// It imports only composed.mts and mcp-app.mts, so it runs in a browser, a server or a test beside them. Apps vendor it
// from a release as `ouro-a2ui.mts`, beside `ouro-composed.mts` and `ouro-mcp-app.mts`; `a2ui-catalog.mts` writes the
// catalogs.



/** Ouro HX's catalog id; an app's catalog, with its actions, takes its own. */
const HX_CATALOG_ID = "https://ui.ouroboros.bot/a2ui/v1/catalog.json";
/** The catalog-scope extension key that carries what each action's button does. */
const EXTENSION = "bot_ouroboros_hx";
/** The action-egress extension key on every A2UI `action` a composed button sends. */
const ACTION_EXTENSION = "bot_ouroboros_action";

// Windows' and Android's kits have the same three limits, with the same words (ourostack/ouro-ui-windows#22 and #25,
// ourostack/ouro-ui-android#17), so they and this adapter refuse the same streams (ouro-ui-core#100). A stream nested
// past MAX_NESTING (composed.mts) is refused before any of them is counted.

/**
 * How many components deep a surface's tree may go. A stream names children by id, so no JSON nesting limit bounds the
 * tree's depth. validateMessages counts it on its walk from root, where it first meets each component, as the kits
 * count; resolveSurface counts it in the tree it resolves, where a child two components share sits under each of them
 * and can go deeper (ouro-ui-core#204). Past it, a stream is refused, so neither a long chain nor a shared child can
 * exhaust the stack.
 */
const MAX_DEPTH = 24;

/** The problem at the first component past MAX_DEPTH, in the words the kits share. */
const deepAt = (id        ) => `The tree is more than ${MAX_DEPTH} components deep at ${id}; nest less.`;

/**
 * How many nodes one surface may resolve to. A child that components share, or a template over a list, resolves once
 * for each place it appears; a surface past it is refused, so no stream can exhaust memory or hang the screen.
 */
const MAX_NODES = 5000;

/**
 * How much one surface may copy out of its data model and its messages. Each value a node shows or sends costs one, a
 * text one more per character, a list one more per item, and an object one more per key and per character of the key;
 * each item and each key's value then costs its own. A value bound to the data is copied into every node that shows
 * it, so a template over a long list multiplies it; a surface past it is refused, so no stream can exhaust memory.
 */
const MAX_SIZE = 1_000_000;

// ---------------------------------------------------------------------------------------------------------------
// Reading a catalog back (renderers and the validator take the JSON, not the action set)
// ---------------------------------------------------------------------------------------------------------------

/** An A2UI catalog read back: Ouro's own catalog (composed.mts). */
                                    

/** Reads a catalog this file wrote. Its component specs are HX's, or the app's own that the catalog declares and `localComponentProblems` accepts, so a hand-edited catalog can't widen HX's. */
function loadCatalog(cat         )                {
  const c = cat                                                                                                                                                                                                      ;
  if (!c || typeof c.catalogId !== "string" || !c.components) throw new Error("not an A2UI catalog: it has no catalogId or components. Fix: pass a catalog ouro-a2ui wrote.");
  const ext = c.metadata?.extensions?.[EXTENSION];
  const actions = ext?.actions ?? {};
  const local = ext?.components ?? {};
  const bad = localComponentProblems(local);
  if (bad.length) throw new Error(`catalog ${c.catalogId}: ${bad.join(" ")} Fix: regenerate it with ouro-a2ui catalog.`);
  // An action's label names its button and its confirm sheet, and a field's label names its row: each is a well-formed
  // name (Ouro HX's accessible-name rule), as defineAction already holds the declarations a catalog is generated from.
  for (const [id, a] of Object.entries(actions)) {
    const labels                      = [[`${id}'s label`, a?.label], ...Object.entries(a?.input ?? {}).map(([k, f])                    => [`${id}'s input ${k}'s label`, f?.label])];
    for (const [what, label] of labels) {
      const fault = nameFault(label);
      if (fault) throw new Error(`catalog ${c.catalogId}: ${what} ${fault}`);
    }
  }
  const components                                = {};
  for (const name of Object.keys(c.components)) {
    const spec = name === "ActionButton" ? ACTION_BUTTON : (own(COMPONENTS, name) ?? own(local, name));
    if (!spec) throw new Error(`catalog ${c.catalogId}: component ${name} is not Ouro HX's, and the catalog doesn't declare it as the app's own. Fix: regenerate it with ouro-a2ui catalog.`);
    components[name] = spec;
  }
  return { catalogId: c.catalogId, components, actions };
}

// ---------------------------------------------------------------------------------------------------------------
// The validator
// ---------------------------------------------------------------------------------------------------------------

/** A problem in A2UI's standard validation error format, plus the typed refusal when one applies. */
                          
                                                                          
                     
                          
                                                                                               
               
                  
                    
 

const IDENT = /^[\p{XID_Start}_][\p{XID_Continue}]*$/u;
const isCall = (v         ) => isObj(v) && "@call" in v;
const MESSAGE_KEYS = ["createSurface", "updateComponents", "updateDataModel", "deleteSurface", "callRendererFunction", "agentFunctionResponse"];

/** Why an agent can't press a button through the screen: the message for a `callRendererFunction`. */
const functionCallProblem = (cat               , name         )                                         => agentPressProblem(cat, name);

                
                     
                      
                    
 

function checkDynamic(w      , v         , kind                                            , path        )       {
  if (isCall(v)) {
    w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path, message: "This catalog has no functions; bind to the data model with {\"@path\"} or give the value." });
    return;
  }
  if (isBinding(v)) return;
  const ok =
    kind === "string" ? typeof v === "string"
    : kind === "boolean" ? typeof v === "boolean"
    : kind === "strings" ? Array.isArray(v) && v.every((s) => typeof s === "string")
    : v !== undefined && !(isObj(v) && Object.keys(v).some((k) => k.startsWith("@")));
  if (!ok) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path, message: `Expected ${kind === "strings" ? "a list of strings" : kind === "value" ? "a value" : `a ${kind}`} or {"@path"}, got ${JSON.stringify(v)}.` });
}

function checkInput(w      , action               , id        , input         , path        )       {
  if (action.personOnly) {
    if (input !== undefined && !(isObj(input) && Object.keys(input).length === 0)) {
      w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path, message: action.personOnly.refusal.summary, refusal: action.personOnly.refusal });
    }
    return;
  }
  if (input !== undefined && !isObj(input)) {
    w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path, message: "input is an object of field values." });
    return;
  }
  const given = (input ?? {})                           ;
  for (const [name, v] of Object.entries(given)) {
    const f = own(action.input, name);
    const at = `${path}/${name}`;
    if (!f) {
      w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: at, message: `${id} has no input ${name}; its fields are ${Object.keys(action.input).join(", ") || "none"}.` });
      continue;
    }
    if (isCall(v)) checkDynamic(w, v, "value", at);
    if (isBinding(v) || isCall(v)) continue;
    const ok = f.kind === "string" ? typeof v === "string" : f.kind === "boolean" ? typeof v === "boolean" : f.kind === "enum" ? typeof v === "string" && (f.values ?? []).includes(v) : typeof v === "number" && (f.kind === "number" || Number.isInteger(v));
    if (!ok) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: at, message: `${f.label} is ${f.kind === "enum" ? `one of ${(f.values ?? []).join(", ")}` : f.kind === "integer" ? "an integer" : `a ${f.kind}`}, got ${JSON.stringify(v)}.` });
  }
  for (const [name, f] of Object.entries(action.input)) {
    // `in` would find a required field named constructor or toString on every object (ouro-ui-core#90).
    if (!f.optional && !Object.hasOwn(given, name)) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path, message: `${id} needs ${name} (${f.label}) prepared before the person can press it.` });
  }
}

/** Every pointer a component names (a binding or a template's path) that would reach an object's prototype. */
function unsafePointers(w      , v         , path        )       {
  if (Array.isArray(v)) return v.forEach((x, i) => unsafePointers(w, x, `${path}/${i}`));
  if (!isObj(v)) return;
  const pointer = isBinding(v) ? v["@path"] : typeof v.componentId === "string" && typeof v.path === "string" ? v.path : undefined;
  if (pointer !== undefined && !isSafePointer(pointer)) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path, message: `${JSON.stringify(pointer)} points into the data model, never through __proto__, constructor or prototype.` });
  for (const [k, x] of Object.entries(v)) unsafePointers(w, x, `${path}/${k}`);
}

function checkComponent(w      , comp         , path        , refs                     , ids             )       {
  unsafePointers(w, comp, path);
  if (!isObj(comp)) {
    w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path, message: "A component is an object with id and component." });
    return;
  }
  const { id, component } = comp;
  if (typeof id !== "string" || !IDENT.test(id)) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: `${path}/id`, message: `id ${JSON.stringify(id)} is not an identifier: letters, digits and _, not starting with a digit (user_card, not user-card).` });
  else ids.add(id);
  const spec = typeof component === "string" ? own(w.cat.components, component) : undefined;
  if (!spec) {
    w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: `${path}/component`, message: `${JSON.stringify(component)} is not in this catalog; use one of ${Object.keys(w.cat.components).join(", ")}.` });
    return;
  }
  if ("@catalogId" in comp && comp["@catalogId"] !== w.cat.catalogId) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: `${path}/@catalogId`, message: `This renderer has only the catalog ${w.cat.catalogId}.` });
  for (const key of Object.keys(comp)) {
    if (key === "id" || key === "component" || key === "@catalogId" || key === "@metadata" || key === "@accessibility") continue;
    if (!Object.hasOwn(spec.props, key)) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: `${path}/${key}`, message: `${component} has no ${key}${Object.keys(spec.props).length ? `; its props are ${Object.keys(spec.props).join(", ")}` : ""}.` });
  }
  if (isObj(comp["@accessibility"])) {
    for (const [k, v] of Object.entries(comp["@accessibility"])) {
      if (k === "label" || k === "description") checkDynamic(w, v, "string", `${path}/@accessibility/${k}`);
      else if (k === "hidden") checkDynamic(w, v, "boolean", `${path}/@accessibility/${k}`);
    }
  }
  for (const [key, p] of Object.entries(spec.props)) {
    const v = comp[key];
    const at = `${path}/${key}`;
    if (v === undefined) {
      if (p.required) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: at, message: `${component} needs ${key}: ${p.description}` });
      continue;
    }
    const t = p.type;
    switch (t.kind) {
      case "string":
      case "strings":
      case "boolean":
        checkDynamic(w, v, t.kind, at);
        break;
      case "enum":
        if (typeof v !== "string" || !t.values.includes(v)) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: at, message: `${key} is one of ${t.values.join(", ")}, got ${JSON.stringify(v)}.` });
        break;
      case "level":
        if (v !== 1 && v !== 2 && v !== 3) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: at, message: `level is 1, 2 or 3, got ${JSON.stringify(v)}.` });
        break;
      case "children":
        if (Array.isArray(v)) v.forEach((c, i) => (typeof c === "string" ? refs.set(c, `${at}/${i}`) : w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: `${at}/${i}`, message: "A child is a component id." })));
        else if (isObj(v) && typeof v.componentId === "string" && typeof v.path === "string" && Object.keys(v).length === 2) refs.set(v.componentId, `${at}/componentId`);
        else w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: at, message: "children is a list of component ids, or a template { componentId, path }." });
        break;
      case "terms":
        if (isBinding(v)) break;
        if (!Array.isArray(v)) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: at, message: "items is a list of { term, detail }, or {\"@path\"} to one." });
        else
          v.forEach((it, i) => {
            if (!isObj(it) || Object.keys(it).some((k) => k !== "term" && k !== "detail")) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: `${at}/${i}`, message: "Each item is { term, detail }." });
            else
              for (const k of ["term", "detail"]) {
                if (it[k] === undefined) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: `${at}/${i}/${k}`, message: `Each item needs ${k}.` });
                else checkDynamic(w, it[k], "string", `${at}/${i}/${k}`);
              }
          });
        break;
      case "path":
        if (!isBinding(v)) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: at, message: `${key} is {"@path": "/..."}: where the person's answer goes in the data model.` });
        break;
      case "action":
        if (typeof v !== "string" || !own(w.cat.actions, v)) w.problems.push({ code: "VALIDATION_FAILED", surfaceId: w.surfaceId, path: at, message: `${JSON.stringify(v)} is not one of the app's actions: ${Object.keys(w.cat.actions).join(", ")}.` });
        break;
      case "input":
        break;
    }
  }
  if (component === "ActionButton" && typeof comp.action === "string" && own(w.cat.actions, comp.action)) checkInput(w, own(w.cat.actions, comp.action) , comp.action, comp.input, `${path}/input`);
}

/**
 * Every problem in a stream of A2UI messages against a catalog: the envelope, each component and its props, every
 * child id resolving, one root per surface, no cycles, and the action rules; then, for a stream that has none, every
 * problem the composed tree's validator finds in the tree each surface resolves to, such as a name bound to data that
 * isn't one (Ouro HX's accessible-name rule). An empty list means it renders.
 */
function validateMessages(catalogJson         , messages         )            {
  const cat = loadCatalog(catalogJson);
  const problems            = [];
  if (!Array.isArray(messages)) return [{ code: "VALIDATION_FAILED", path: "", message: "Send a list of A2UI messages." }];
  // Checked first, without recursion, so no walk below can exhaust the stack (ouro-ui-core#205).
  const nested = tooNestedAt(messages);
  if (nested !== undefined) return [{ code: "VALIDATION_FAILED", ...tooNested(nested) }];
  const surfaces = new Map                                                                      ();
  messages.forEach((m, i) => {
    const at = `/${i}`;
    if (!isObj(m) || m.version !== A2UI_VERSION) {
      problems.push({ code: "VALIDATION_FAILED", path: `${at}/version`, message: `Every message has "version": "${A2UI_VERSION}".` });
      return;
    }
    const keys = Object.keys(m).filter((k) => k !== "version");
    const key = keys[0];
    if (keys.length !== 1 || !key || !MESSAGE_KEYS.includes(key)) {
      problems.push({ code: "VALIDATION_FAILED", path: at, message: `A message has exactly one of ${MESSAGE_KEYS.join(", ")}.` });
      return;
    }
    const body = m[key];
    if (!isObj(body)) {
      problems.push({ code: "VALIDATION_FAILED", path: `${at}/${key}`, message: `${key} is an object.` });
      return;
    }
    if (key === "callRendererFunction") {
      const call = isObj(body.callFunction) ? body.callFunction["@call"] : undefined;
      const p = functionCallProblem(cat, call);
      problems.push({ code: "INVALID_FUNCTION_CALL", functionCallId: typeof body.functionCallId === "string" ? body.functionCallId : "", path: `${at}/callRendererFunction/callFunction`, message: p.message, ...(p.refusal ? { refusal: p.refusal } : {}) });
      return;
    }
    if (key === "agentFunctionResponse") {
      problems.push({ code: "INVALID_FUNCTION_CALL", path: `${at}/agentFunctionResponse`, message: "This catalog's renderers call no agent functions, so there is nothing to answer." });
      return;
    }
    const surfaceId = body.surfaceId;
    if (typeof surfaceId !== "string" || surfaceId === "") {
      problems.push({ code: "VALIDATION_FAILED", path: `${at}/${key}/surfaceId`, message: "surfaceId is a non-empty string." });
      return;
    }
    const w       = { cat, problems, surfaceId };
    if (key === "createSurface") {
      if (surfaces.has(surfaceId)) problems.push({ code: "INTEGRITY_ERROR", surfaceId, path: `${at}/createSurface/surfaceId`, message: `Surface ${surfaceId} already exists; delete it first or use another id.` });
      if (body.catalogId !== cat.catalogId) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: `${at}/createSurface/catalogId`, message: `catalogId is ${cat.catalogId}.` });
      if ("theme" in body) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: `${at}/createSurface/theme`, message: "A2UI v1.0 has no theme; the app's HX theme styles the surface." });
      if ("dataModel" in body && !isObj(body.dataModel)) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: `${at}/createSurface/dataModel`, message: "dataModel is an object." });
      surfaces.set(surfaceId, new Map());
    } else if (!surfaces.has(surfaceId)) {
      problems.push({ code: "VALIDATION_FAILED", surfaceId, path: `${at}/${key}/surfaceId`, message: `Create surface ${surfaceId} before ${key}.` });
      return;
    }
    if (key === "deleteSurface") {
      surfaces.delete(surfaceId);
      return;
    }
    if (key === "updateDataModel") {
      const pointer = body.path === undefined ? "" : body.path;
      if (typeof pointer !== "string" || (pointer !== "" && !isDataPointer(pointer))) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: `${at}/updateDataModel/path`, message: "path is a JSON pointer starting with /." });
      else if ("value" in body) {
        // The value lands one level deeper for each segment of its pointer, so the data model stays within MAX_NESTING.
        const deep = writeTooNested(pointer, body.value, `${at}/updateDataModel/path`, `${at}/updateDataModel/value`);
        if (deep) problems.push({ code: "VALIDATION_FAILED", surfaceId, ...deep });
      }
      if (!("value" in body)) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: `${at}/updateDataModel/value`, message: "updateDataModel needs value (null deletes)." });
      return;
    }
    const list = body.components;
    if (list === undefined && key === "createSurface") return;
    if (!Array.isArray(list)) {
      problems.push({ code: "VALIDATION_FAILED", surfaceId, path: `${at}/${key}/components`, message: "components is a list." });
      return;
    }
    const byId = surfaces.get(surfaceId) ;
    list.forEach((c, j) => {
      const cpath = `${at}/${key}/components/${j}`;
      const ids = new Set        ();
      checkComponent(w, c, cpath, new Map(), ids);
      if (isObj(c) && typeof c.id === "string") byId.set(c.id, { comp: c, path: cpath });
    });
  });
  // The tree each surface ends with: every child resolves, one root, no cycles.
  for (const [surfaceId, byId] of surfaces) {
    if (byId.size === 0) continue;
    if (!byId.has("root")) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: "", message: "One component must have id root; it is what the surface shows." });
    for (const { comp, path } of byId.values()) {
      for (const [child, at] of childRefs(comp, path)) {
        if (!byId.has(child)) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: at, message: `No component has id ${child}.` });
        if (child === "root") problems.push({ code: "VALIDATION_FAILED", surfaceId, path: at, message: "root can't be a child." });
      }
    }
    const seen = new Set        ();
    let deep = false;
    const visit = (id        , stack          )       => {
      if (stack.includes(id)) {
        problems.push({ code: "VALIDATION_FAILED", surfaceId, path: byId.get(id) .path, message: `The tree loops: ${[...stack, id].join(" > ")}.` });
        return;
      }
      if (seen.has(id) || !byId.has(id)) return;
      // The first component past MAX_DEPTH is reported, once a surface, and the walk goes no deeper.
      if (stack.length >= MAX_DEPTH) {
        if (!deep) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: byId.get(id) .path, message: deepAt(id) });
        deep = true;
        return;
      }
      for (const [child] of childRefs(byId.get(id) .comp, "")) visit(child, [...stack, id]);
      seen.add(id);
    };
    if (byId.has("root")) visit("root", []);
  }
  if (problems.length) return problems;
  // The tree each surface resolves to, with the data as the stream leaves it, passes the composed tree's own validator,
  // so a name bound to the data meets Ouro HX's accessible-name rule (name.well-formed) as a written one does.
  for (const [surfaceId, s] of applyMessages(messages)) {
    const byId = surfaces.get(surfaceId);
    let tree                 ;
    try {
      tree = resolveSurface(catalogJson, s);
    } catch (e) {
      // A child two components share resolves under each, so the resolved tree can go deeper than the walk above counts.
      if (e instanceof TooDeep) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: byId?.get(e.id)?.path ?? "", message: e.message });
      else if (e instanceof TooBig) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: "", message: `Surface ${surfaceId} ${e.rest}` });
      else throw e;
      continue;
    }
    if (!tree || !byId) continue;
    for (const p of validateTree(cat, tree)) problems.push({ code: "VALIDATION_FAILED", surfaceId, path: streamPath(tree, p.path, byId), message: p.message, ...(p.refusal ? { refusal: p.refusal } : {}) });
  }
  return problems;
}

/** Where a problem in a resolved tree sits in the stream: the component its node came from, then the prop's own key. */
function streamPath(tree          , treePath        , byId                               )         {
  const cut = treePath.indexOf("/props/");
  let node                       = tree;
  for (const m of (cut < 0 ? treePath : treePath.slice(0, cut)).matchAll(/\/children\/(\d+)/g)) node = node?.children[Number(m[1])];
  const at = node === undefined ? undefined : byId.get(node.id)?.path;
  if (at === undefined) return "";
  return cut < 0 ? at : `${at}/${treePath.slice(cut + "/props/".length).replace(/^@label/, "@accessibility/label")}`;
}

function childRefs(comp                         , path        )                     {
  const out                     = [];
  const v = comp.children;
  if (Array.isArray(v)) v.forEach((c, i) => typeof c === "string" && out.push([c, `${path}/children/${i}`]));
  else if (isObj(v) && typeof v.componentId === "string") out.push([v.componentId, `${path}/children/componentId`]);
  return out;
}

// ---------------------------------------------------------------------------------------------------------------
// The reference resolver: what every renderer must show
// ---------------------------------------------------------------------------------------------------------------

/** A resolved node is a node of Ouro's composed tree (composed.mts); A2UI's sourceComponentId is its id. */
                                    

                   
                    
                                                   
             
 

/** Applies a stream to surfaces. Throws on a stream the validator would reject; validate first. */
function applyMessages(messages                    , surfaces = new Map                 ())                       {
  for (const m of messages                                             ) {
    if (m.createSurface) {
      const b = m.createSurface;
      const s          = { catalogId: String(b.catalogId), components: new Map(), data: (b.dataModel        ) ?? {} };
      for (const c of (b.components                             ) ?? []) s.components.set(String(c.id), c);
      surfaces.set(String(b.surfaceId), s);
    } else if (m.updateComponents) {
      const s = surfaces.get(String(m.updateComponents.surfaceId)) ;
      for (const c of m.updateComponents.components                             ) s.components.set(String(c.id), c);
    } else if (m.updateDataModel) {
      const s = surfaces.get(String(m.updateDataModel.surfaceId)) ;
      s.data = setPointer(s.data, String(m.updateDataModel.path ?? "/"), m.updateDataModel.value        );
    } else if (m.deleteSurface) surfaces.delete(String(m.deleteSurface.surfaceId));
  }
  return surfaces;
}

/** Resolves a pointer in a scope: absolute from the root, relative from the template item's path. */
const scoped = (scope        , p        ) => (p.startsWith("/") ? p : p === "" ? scope : `${scope}/${p}`);

function resolveValue(data      , scope        , v         )                   {
  if (isBinding(v)) return getPointer(data, scoped(scope, v["@path"]));
  return v        ;
}

/** A surface past MAX_NODES or MAX_SIZE; `rest` follows "Surface <id>" in the problem validateMessages reports. */
class TooBig extends Error {
           rest        ;
  constructor(rest        ) {
    super(`A surface ${rest}`);
    this.rest = rest;
  }
}

/** A surface that resolves deeper than MAX_DEPTH; `id` is the first component past it. */
class TooDeep extends Error {
           id        ;
  constructor(id        ) {
    super(deepAt(id));
    this.id = id;
  }
}

/**
 * One surface as every renderer must show it, from a stream validateMessages accepts: it recurses once per level of the
 * tree. Throws, as validateMessages reports, when the surface resolves more than MAX_DEPTH components deep, to more than
 * MAX_NODES nodes or copies more than MAX_SIZE of data, so even a stream nobody validated can't exhaust the stack or
 * memory.
 */
function resolveSurface(catalogJson         , surface         , options                 = {})                  {
  const cat = loadCatalog(catalogJson);
  const root = surface.components.get("root");
  if (!root) return null;
  let nodes = 0;
  let left = MAX_SIZE;
  const spend = (cost        )       => {
    left -= cost;
    if (left < 0) throw new TooBig(`resolves to more than ${MAX_SIZE} characters of data; show less of it, or fewer list items.`);
  };
  // A value the tree copies, charged before it is copied; the walk stops as soon as the budget runs out.
  const take =     (v   )    => {
    const todo            = [v];
    while (todo.length) {
      const x = todo.pop();
      spend(1);
      if (typeof x === "string") spend(x.length);
      else if (Array.isArray(x)) {
        spend(x.length);
        for (const y of x) todo.push(y);
      } else if (isObj(x)) {
        for (const [k, y] of Object.entries(x)) {
          spend(k.length + 1);
          todo.push(y);
        }
      }
    }
    return v;
  };
  // `depth` counts the node itself, so root is 1 and the first node past MAX_DEPTH is refused before it resolves.
  const node = (comp                         , scope        , depth        )           => {
    if (depth > MAX_DEPTH) throw new TooDeep(String(comp.id));
    if (++nodes > MAX_NODES) throw new TooBig(`resolves to more than ${MAX_NODES} components; show fewer, or fewer list items.`);
    const name = String(comp.component);
    const spec = cat.components[name] ;
    const props      = {};
    const children             = [];
    for (const [key, p] of Object.entries(spec.props)) {
      const raw = comp[key];
      const t = p.type;
      switch (t.kind) {
        case "string":
          if (raw !== undefined) props[key] = asText(take(resolveValue(surface.data, scope, raw)));
          else if (p.required) props[key] = "";
          break;
        case "strings": {
          const v = take(resolveValue(surface.data, scope, raw));
          props[key] = Array.isArray(v) ? v.map((x) => asText(x)) : [];
          break;
        }
        case "boolean": {
          const v = raw === undefined ? t.default : resolveValue(surface.data, scope, raw);
          props[key] = v === true;
          break;
        }
        case "enum":
          props[key] = typeof raw === "string" ? raw : t.default;
          break;
        case "level":
          props[key] = typeof raw === "number" ? raw : t.default;
          break;
        case "terms": {
          const v = take(resolveValue(surface.data, scope, raw));
          const base = isBinding(raw) ? scoped(scope, raw["@path"]) : scope;
          props[key] = Array.isArray(v)
            ? v.map((it, i) => ({
                term: asText(take(resolveValue(surface.data, isBinding(raw) ? `${base}/${i}` : scope, isObj(it) ? it.term : undefined))),
                detail: asText(take(resolveValue(surface.data, isBinding(raw) ? `${base}/${i}` : scope, isObj(it) ? it.detail : undefined))),
              }))
            : [];
          break;
        }
        case "children": {
          if (Array.isArray(raw)) {
            for (const id of raw) {
              const c = surface.components.get(String(id));
              if (c) children.push(node(c, scope, depth + 1));
            }
          } else if (isObj(raw)) {
            const base = scoped(scope, String(raw.path));
            const list = getPointer(surface.data, base);
            const tpl = surface.components.get(String(raw.componentId));
            if (Array.isArray(list) && tpl) list.forEach((_, i) => children.push(node(tpl, `${base}/${i}`, depth + 1)));
          }
          break;
        }
        case "path":
          props[key] = isBinding(raw) ? absolute(scoped(scope, raw["@path"])) : "";
          break;
        case "action":
        case "input":
          break;
      }
    }
    if (name === "ActionButton") {
      // Bindings stay bindings here; once the tree is whole, live() reads those no field writes and adds the catalog's props.
      const id = String(comp.action);
      // Object.fromEntries keeps a key named __proto__ as a field the validator sees, where assigning it would set the
      // input's prototype (ouro-ui-core#90).
      const given = !cat.actions[id] .personOnly && isObj(comp.input) ? Object.entries(comp.input) : [];
      const input      = Object.fromEntries(given.map(([k, v]) => [k, isBinding(v) ? { "@path": absolute(scoped(scope, v["@path"])) } : take((v        ) ?? null)]));
      Object.assign(props, { action: id, input });
    }
    if (isObj(comp["@accessibility"]) && comp["@accessibility"].label !== undefined) props["@label"] = asText(take(resolveValue(surface.data, scope, comp["@accessibility"].label)));
    return { id: String(comp.id), component: name, props, children };
  };
  return live(cat, node(root, "", 1), surface.data, options, take);
}

/** A pointer that starts at the data model's root. */
const absolute = (p        ) => (p.startsWith("/") ? p : `/${p}`);

/**
 * The tree with each button input bound to a path no field writes read from the data now, as before fields existed;
 * one bound to a field the person fills in stays bound, so a press sends their answer (composed.mts resolveButton).
 */
function live(cat         , tree          , data      , options                , take                )           {
  const written = new Set        ();
  const collect = (n          )       => {
    if (INPUT_COMPONENTS.includes(n.component) && typeof n.props.value === "string") written.add(n.props.value);
    n.children.forEach(collect);
  };
  collect(tree);
  const fix = (n          )           => {
    const children = n.children.map(fix);
    if (n.component !== "ActionButton" || !isObj(n.props.input)) return { ...n, children };
    const { action, input: prepared, "@label": label, ...rest } = n.props;
    // A value read from the data is a value: one shaped like a binding is sent as its text, never followed.
    const read = (p        )       => {
      const v = take(getPointer(data, p)) ?? null;
      return isBinding(v) ? asText(v) : v;
    };
    const input      = Object.fromEntries(Object.entries(prepared       ).map(([k, v]) => [k, isBinding(v) && !written.has(v["@path"]) ? read(v["@path"]) : v]));
    // The catalog's props, computed once per button, so the app's label resolver is asked once per field.
    const props      = { ...rest, ...actionButtonProps(cat, String(action), input, options), ...(label !== undefined ? { "@label": label } : {}) };
    return { ...n, props, children };
  };
  return fix(tree);
}

/** Every surface a stream leaves, resolved; the validator's problems instead when it has any. */
function resolveMessages(catalogJson         , messages                    , options                 = {})                                                                          {
  const problems = validateMessages(catalogJson, messages);
  if (problems.length) return { problems };
  const surfaces                                  = {};
  for (const [id, s] of applyMessages(messages)) surfaces[id] = resolveSurface(catalogJson, s, options);
  return { surfaces };
}

/**
 * The A2UI `action` message a composed button sends when the person presses it (after confirming, for a
 * consequential one). A person-only button never sends one: it hands the person to the app's own screen. `origin`, how
 * the press arrived, rides in Ouro's extension beside the consent, for the app's record of the call.
 */
function actionMessage(args                                                                                                                                  )      {
  const press = personPress(args.button, args.confirmed, undefined, args.origin);
  return {
    version: A2UI_VERSION,
    action: {
      name: press.action,
      surfaceId: args.surfaceId,
      sourceComponentId: args.sourceComponentId,
      timestamp: args.timestamp,
      userMessage: press.label,
      context: press.input,
      metadata: { extensions: { [ACTION_EXTENSION]: { consent: press.consent, by: press.by, ...(press.confirmed ? { confirmed: true } : {}), ...(press.origin ? { origin: press.origin } : {}) } } },
    },
  };
}

// ---------------------------------------------------------------------------------------------------------------
// MCP Apps: a tool result that carries an A2UI stream (src/mcp-app.mts carries Ouro's tree itself)
// ---------------------------------------------------------------------------------------------------------------

/**
 * A tool result carrying A2UI messages: `content` is the text an agent and a text-only host read, and
 * `structuredContent.a2ui` the surface the view renders. Throws, with the problems, when the messages don't validate.
 */
function mcpAppToolResult(args                                                                  ) {
  const problems = validateMessages(args.catalog, args.messages);
  if (problems.length) throw new Error(`the A2UI messages don't validate: ${problems.map((p) => `${p.path} ${p.message}`).join("; ")}`);
  return {
    content: [{ type: "text"         , text: args.text }],
    structuredContent: { a2ui: { version: A2UI_VERSION, catalogId: loadCatalog(args.catalog).catalogId, messages: args.messages           } },
  };
}


const FLUID_VERSION = 1;

// FLUID_VERSION above is the version of Ouro Fluid's program format. (No comment goes before the first statement:
// shadcn's CLI drops it when web's registry installs this file.)
//
// Ouro Fluid: a surface's behaviour as data. A program says what a surface holds (typed state), what it shows (views of
// compact blocks over Ouro's composed components) and what its own controls do (events of steps). Core lowers a
// program to Ouro's composed tree (src/composed.mts) and runs it: the same program checked when an app builds, or a new
// one, or a patch to one, lowered live inside an installed app, with no executable code in either. Decision:
// docs/decisions/2026-12-14-ouro-fluid.md.
//
// What keeps it safe. A program can only show the catalog's components and press the app's declared actions: every
// ActionButton takes its label, consent and confirm sheet from the catalog, and every tree it gives passes
// validateTree. Its own controls are ViewButtons, which change only the surface's state and never reach the app. A
// field writes only the surface's state or a fixed data pointer. Nothing it can't do is skipped quietly: an unknown
// block, modifier, component, state, view, event or action is a problem with its path, and nothing renders.
//
// What keeps state. State lives in a run, plain JSON, keyed by the names the program gives it, never by where a block
// sits: a patch that rearranges the views keeps every value whose name and type it keeps (`carryRun`), a peek records
// where the person was and `back` returns them there, and a timer keeps an absolute end so it runs through a peek, a
// patch and a relaunch.
//
// Every function is pure and takes the time (`now`, integer milliseconds since the epoch) from its caller, so each kit
// replays standard/hx/fluid/cases/ alike. It imports only composed.mts. Apps vendor it from a release as
// `ouro-fluid.mts`, beside `ouro-composed.mts`.


// ---------------------------------------------------------------------------------------------------------------
// The program
// ---------------------------------------------------------------------------------------------------------------

/** A block: exactly one component key (`heading`, `button`, `for` …) and its modifiers. */
                                               
/** A step of an event: exactly one step key (`next`, `peek` …), and `when`. */
                                              
/** A state cell: one type key and its start. */
                                                                                                               

/**
 * A surface's behaviour: `state` it holds by name, `views` it shows (each a column of blocks), the view it starts on and
 * what each of its own events does (`on`). Ids, views, states and events are names a person never sees.
 */
                               
           
                                                                                                  
               
                
                                          
                                             
                                        
                                                                                                                               
                                           
 

/** A read the host runs for a surface: one of the app's actions whose consent is read, and its input. */
                            
                 
                                    
 

/**
 * A live edit to a program: views, states and events by name, replaced or, with null, removed; `blocks` replaces the
 * block with that id wherever it is (or removes it, with null), and a replacement without an id keeps that one.
 */
                             
                                                                                                                          
                
                                                 
               
                 
                                                    
                                                  
                                               
                                               
                                                  
 

/** Where a person is in a surface: a view, and on the view they left for a peek, what they pressed and saw. */
                             
               
                                                                                            
                 
                                                                                                             
                  
 

/**
 * A surface's state, plain JSON so an app can keep it: each state's value by name (text: text or null; flag: true or
 * false; index: a whole number from 0; timer: `{ endsAt }` running, `{ left }` paused, in whole seconds, or null), and
 * the views the person went through, the one they see last.
 */
                           
                                   
                      
 

/**
 * A press of a ViewButton, or of the platform's own back (`$back`: an edge swipe, a sheet's drag, Escape), which leaves
 * a peek exactly as a `back` step does. `from` is the pressed node's id and `anchor` the topmost node the person can see.
 */
                             
             
                             
                            
                              
 

/** A problem: a JSON pointer into what was given (a program, a patch, a press or a write), and one sentence. */
                                       

/** The reserved press for a platform's own back gesture or key. */
const FLUID_BACK = "$back";
/** Most nodes a view may render, so a list can't grow a surface past what a renderer draws smoothly. */
const FLUID_MAX_NODES = 2000;
/** Most blocks a program may hold, counting every view. */
const FLUID_MAX_BLOCKS = 1000;
/** Most views a person may peek through before they go back. */
const FLUID_MAX_STACK = 16;
/** Most bytes a program or a patch may take as UTF-8 JSON, so a host can refuse a large one before parsing deeper. */
const FLUID_MAX_BYTES = 262144;
/** Most lists and objects deep a program or a patch may nest: under the 128 levels common JSON readers allow by default. */
const FLUID_MAX_DEPTH = 64;
/** The data model pointer under which a surface's text and flag states are written by its fields: `/@/<name>`. */
const FLUID_STATE_ROOT = "/@";
/** The id of every render's root node, which holds the view the person is on (its id the view's name). */
const FLUID_ROOT = "surface";

/** A catalog that also holds ViewButton, the component a program's own controls render as. */
const fluidCatalog = (cat         )          => ({ ...cat, components: { ...cat.components, ViewButton: VIEW_BUTTON } });

// ---------------------------------------------------------------------------------------------------------------
// Values: references, text with references in it, and conditions
// ---------------------------------------------------------------------------------------------------------------

                                      
                                                                                                                                             
                                        
                                                           
                  
                                                                                                                                            

                                                                 
                                
const STATE_TYPES                       = ["text", "flag", "index", "timer"];
const STATE_PROPS                                                 = { text: [""], flag: [""], index: ["", "n", "count", "first", "last"], timer: ["", "left", "running", "paused", "done"] };
const NAME_SHAPE = /^[a-z][A-Za-z0-9]*$/;
const ID_SHAPE = /^[A-Za-z][A-Za-z0-9_-]*$/;
/** Names a pointer never follows (isSafePointer), so no state, event, view or block may take one. */
const RESERVED = new Set(["constructor", "prototype"]);
const NAME = { test: (name        ) => NAME_SHAPE.test(name) && !RESERVED.has(name) };
const ID = { test: (name        ) => ID_SHAPE.test(name) && !RESERVED.has(name) };

/** Whether a component is Ouro HX's own (or a button), which a program places with a block of its own, never a part. */
const isHxName = (name        ) => Object.hasOwn(COMPONENTS, name) || name === "ActionButton" || name === "ViewButton";
const isRefText = (s        ) => s.startsWith("/") || s.startsWith("@") || s.startsWith(".") || s.startsWith("$");
/** Whether two JSON values are the same: lists item by item, objects key by key in any order. */
function sameJson(a                  , b                  )          {
  if (a === b) return true;
  if (Array.isArray(a)) return Array.isArray(b) && a.length === b.length && a.every((x, i) => sameJson(x, b[i]));
  if (!isObj(a) || !isObj(b)) return false;
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length && keys.every((k) => Object.hasOwn(b, k) && sameJson(a[k]        , b[k]        ));
}

/** How many bytes text takes as UTF-8, as a host counts it, with no encoder needed (a lone surrogate counts as U+FFFD). */
function utf8Length(text        )         {
  let n = 0;
  for (const c of text) {
    const cp = c.codePointAt(0) ;
    n += cp < 0x80 ? 1 : cp < 0x800 ? 2 : cp < 0x10000 ? 3 : 4;
  }
  return n;
}

/**
 * What is wrong with a value for one of an action's input fields, or undefined: it is of the field's kind, and never an
 * object holding `@path`, which the composed tree reads as a binding to the data rather than as a value.
 */
function inputFault(field                                , v      )                     {
  if (isObj(v) && Object.hasOwn(v, "@path")) return "is an object holding @path, which the composed tree would read as a binding to the data, not a value. Fix: a reference such as /recipe/id, or a value without @path";
  if (v === null) return "is null. Fix: leave the field out to send nothing";
  const ok = field.kind === "string" ? typeof v === "string" : field.kind === "number" ? typeof v === "number" && Number.isFinite(v) : field.kind === "integer" ? Number.isInteger(v) : field.kind === "boolean" ? typeof v === "boolean" : typeof v === "string" && (field.values ?? []).includes(v);
  if (ok) return undefined;
  return `is ${field.kind === "string" ? "text" : field.kind === "number" ? "a number" : field.kind === "integer" ? "a whole number" : field.kind === "boolean" ? "true or false" : `one of ${(field.values ?? []).join(", ")}`}, got ${JSON.stringify(v)}`;
}

/** What is wrong with a literal value of a part's prop, by the kind its spec gives, or undefined. */
function partLiteralFault(t          , v      )                     {
  if (t.kind === "enum") return typeof v === "string" && t.values.includes(v) ? undefined : `is one of ${t.values.join(", ")}`;
  if (t.kind === "level") return v === 1 || v === 2 || v === 3 ? undefined : "is 1, 2 or 3";
  if (t.kind === "terms") return Array.isArray(v) && v.every((it) => isObj(it) && typeof it.term === "string" && typeof it.detail === "string" && Object.keys(it).length === 2) ? undefined : "is a list of { term, detail } text, or a reference to one";
  if (t.kind === "strings") return "is a list of text, or a reference to one";
  return `is a ${t.kind}, which a part's prop can't be`;
}

const ptrUnescape = (k        ) => k.replace(/~1/g, "/").replace(/~0/g, "~");
const ptrEscape = (k        ) => k.replace(/~/g, "~0").replace(/\//g, "~1");

/** Everything a compile step needs to say what is wrong and where. */
               
                           
                                              
                                             
                
                                                           
                 
 

/** Records a problem and gives nothing, for a parse that can't go on. */
function no(cx     , path        , message        )            {
  cx.problems.push({ path, message });
  return undefined;
}

function parseRef(text        , at        , cx     )                  {
  const fail = (why        )            => no(cx, at, `${JSON.stringify(text)} ${why}`);
  if (text === "$value") {
    if (!cx.value) return fail("is the value a press sends, which only an event's steps read.");
    return { kind: "value" };
  }
  if (text.startsWith("@")) {
    const [name = "", prop = "", ...rest] = text.slice(1).split(".");
    const type = own(cx.states, name);
    if (!type) return fail(`names no state of this program; its states are ${Object.keys(cx.states).join(", ") || "none"}.`);
    if (rest.length || !STATE_PROPS[type].includes(prop)) return fail(`reads ${type} state ${name}${prop ? ` as .${prop}` : ""}; a ${type} reads as @${name}${STATE_PROPS[type].filter(Boolean).map((p) => `, @${name}.${p}`).join("")}.`);
    return { kind: "state", name, prop };
  }
  const item = text === "." || text.startsWith("./");
  if (item && !cx.item) return fail("names a list's item, which only a for block's each, where, sort and key read.");
  if (!item && !text.startsWith("/")) return fail("is not a reference: /data/pointer, @state, ./item or $value.");
  const pointer = item ? text.slice(1) : text;
  if (!isSafePointer(pointer)) return fail("names __proto__, constructor or prototype, which no pointer may follow.");
  const raw = pointer === "" || pointer === "/" ? [] : pointer.slice(1).split("/");
  const segs        = [];
  for (const r of raw) {
    if (r.startsWith("@")) {
      const name = r.slice(1);
      const type = own(cx.states, name);
      if (!type || type === "timer") return fail(`puts ${r} in a pointer; a pointer segment is a text, flag or index state by name.`);
      segs.push({ state: name });
    } else segs.push(ptrUnescape(r));
  }
  return { kind: item ? "item" : "data", segs };
}

function parseVal(v                  , at        , cx     )                  {
  if (v === undefined) return undefined;
  if (typeof v === "string" && isRefText(v)) {
    const ref = parseRef(v, at, cx);
    return ref ? { ref } : undefined;
  }
  return { lit: v };
}

/** A list read from a reference: text that isn't a reference would be one word, never a list, so it is refused here. */
function parseSource(v        , at        , cx     )                  {
  // A state is text, a flag, an index or a timer, and a press's value is text: neither is ever a list.
  if (!isRefText(v) || v.startsWith("@") || v.startsWith("$")) return no(cx, at, `${JSON.stringify(v)} is not a reference to a list. Fix: a pointer such as /recipe/steps, an item's ./steps, or a written-out list.`);
  return parseVal(v, at, cx);
}

function parseTpl(v                  , at        , cx     )                  {
  if (v === undefined) return undefined;
  if (typeof v !== "string") return no(cx, at, `is text, with {@state} or {/data} where a value goes; got ${JSON.stringify(v)}.`);
  const parts         = [];
  let lit = "";
  for (let i = 0; i < v.length; i++) {
    const c = v[i] ;
    if ((c === "{" || c === "}") && v[i + 1] === c) {
      lit += c;
      i++;
    } else if (c === "}") return no(cx, at, `has a } with no {; write }} for one.`);
    else if (c === "{") {
      const end = v.indexOf("}", i);
      if (end < 0) return no(cx, at, `has a { with no }; write {{ for one.`);
      const [refText = "", fmt, ...more] = v.slice(i + 1, end).trim().split("|").map((s) => s.trim());
      if (more.length || (fmt !== undefined && fmt !== "clock" && fmt !== "count")) return no(cx, at, `formats {${v.slice(i + 1, end)}} with ${fmt}; a value formats only as |clock (seconds as 4:05) or |count (a list's length).`);
      const ref = parseRef(refText, at, cx);
      if (!ref) return undefined;
      if (lit) parts.push(lit);
      lit = "";
      parts.push(fmt ? { ref, fmt } : { ref });
      i = end;
    } else lit += c;
  }
  if (lit) parts.push(lit);
  return parts;
}

function parseCond(v                  , at        , cx     )                   {
  if (v === undefined) return undefined;
  if (typeof v === "string") {
    const not = v.startsWith("!");
    const ref = parseRef(not ? v.slice(1) : v, at, cx);
    return ref ? (not ? { truthy: ref, not: true } : { truthy: ref }) : undefined;
  }
  const keys = isObj(v) ? Object.keys(v) : [];
  const op = keys[0];
  if (!isObj(v) || keys.length !== 1 || !["eq", "has", "not", "all", "any"].includes(op )) return no(cx, at, `is a condition: "@state", "!@state", or one of {eq: [a, b]}, {has: [a, b]}, {not: c}, {all: [...]}, {any: [...]}.`);
  const arg = v[op ]        ;
  if (op === "not") {
    const c = parseCond(arg, `${at}/not`, cx);
    return c ? { op: "not", c } : undefined;
  }
  if (op === "all" || op === "any") {
    if (!Array.isArray(arg) || !arg.length) return no(cx, `${at}/${op}`, `is a list of conditions.`);
    const cs = arg.map((c, i) => parseCond(c, `${at}/${op}/${i}`, cx));
    return cs.every((c) => c) ? { op, cs: cs           } : undefined;
  }
  if (!Array.isArray(arg) || arg.length !== 2) return no(cx, `${at}/${op}`, `is a pair of values, [a, b].`);
  const a = parseVal(arg[0], `${at}/${op}/0`, cx);
  const b = parseVal(arg[1], `${at}/${op}/1`, cx);
  return a && b ? { op: op                , a, b } : undefined;
}

// ---------------------------------------------------------------------------------------------------------------
// Blocks
// ---------------------------------------------------------------------------------------------------------------

                                                                                                                                                                                                                 

/**
 * Each block: the component it renders as (a part names the app's own; a for renders its items), its modifiers beyond
 * id, when and label, and the ones it needs. Public, so a host can build its admission check from it, as
 * standard/hx/fluid/program.schema.json is built.
 */
const FLUID_BLOCKS                                                                                                               = {
  card: { component: "Card", mods: [] },
  column: { component: "Stack", mods: ["gap"] },
  row: { component: "Stack", mods: ["gap"] },
  heading: { component: "Heading", mods: ["level"] },
  text: { component: "Text", mods: ["muted"] },
  badge: { component: "Badge", mods: ["tone"] },
  image: { component: "Image", mods: ["alt", "aspect"], needs: ["alt"] },
  list: { component: "List", mods: ["item", "ordered"] },
  terms: { component: "DescriptionList", mods: [] },
  separator: { component: "Separator", mods: [] },
  alert: { component: "Alert", mods: ["detail", "tone"] },
  field: { component: "TextField", mods: ["bind", "hint", "number", "multiline"], needs: ["bind"] },
  check: { component: "Checkbox", mods: ["bind", "hint"], needs: ["bind"] },
  choose: { component: "Select", mods: ["bind", "options", "hint"], needs: ["bind", "options"] },
  button: { component: "ViewButton", mods: ["on", "with", "primary", "current"], needs: ["on"] },
  action: { component: "ActionButton", mods: ["input", "primary"] },
  part: { mods: ["props", "children"] },
  for: { mods: ["each", "where", "sort", "key", "take", "empty"], needs: ["each"] },
};
/** The modifiers every block takes. */
const FLUID_BLOCK_MODS                    = ["id", "when", "label"];
/** A modifier whose literal value is a component prop as it is, checked against the catalog's spec. */
const LITERAL_PROPS                                   = { gap: "gap", level: "level", tone: "tone", aspect: "aspect", ordered: "ordered", multiline: "multiline" };

                  
                       
             
                          
                          
                          
             
                         
                        
                                  
                               
                           
                           
                         
                        
                            
                            
                            
                                   
                           
                         
                        
                            
                          
                         
                             
                              
                                      
                            
                                               
 

/** A host part's prop: text with references, a value or reference, or a condition, by the kind its spec gives. */
                                                                               

                                
               
                              
                           
                            
 

/** An action's input as a program gives it: each field the action takes, each literal of its kind, each reference parsed. */
function parseInput(cx     , at        , action        , a               , input     )                  {
  const out                  = [];
  for (const [k, v] of Object.entries(input)) {
    const here = `${at}/${ptrEscape(k)}`;
    const field = own(a.input, k);
    if (field === undefined) {
      cx.problems.push({ path: here, message: `${action} has no input ${k}; its fields are ${Object.keys(a.input).join(", ") || "none"}.` });
      continue;
    }
    const val = parseVal(v, here, cx);
    const fault = val && "lit" in val ? inputFault(field, val.lit) : undefined;
    if (fault) cx.problems.push({ path: here, message: `${action}'s ${k} ${fault}.` });
    else if (val) out.push([k, val]);
  }
  return out;
}

function compileBlocks(v                  , at        , cx          )           {
  if (!Array.isArray(v)) {
    cx.problems.push({ path: at, message: "is a list of blocks." });
    return [];
  }
  return v.map((b, i) => compileBlock(b, `${at}/${i}`, cx)).filter((b)              => b !== undefined);
}

function compileBlock(b      , at        , cx          )                     {
  if (++cx.count.blocks === FLUID_MAX_BLOCKS + 1) cx.problems.push({ path: at, message: `A program holds at most ${FLUID_MAX_BLOCKS} blocks; this is one more.` });
  if (!isObj(b)) return no(cx, at, `A block is an object with one of ${Object.keys(FLUID_BLOCKS).join(", ")}.`);
  const kinds = Object.keys(b).filter((k) => Object.hasOwn(FLUID_BLOCKS, k))                    ;
  if (kinds.length !== 1) return no(cx, at, kinds.length ? `has ${kinds.join(" and ")}; a block is one of them.` : `names no block; a block has one of ${Object.keys(FLUID_BLOCKS).join(", ")}.`);
  const kind = kinds[0] ;
  const def = FLUID_BLOCKS[kind];
  const component = kind === "part" ? (typeof b.part === "string" ? b.part : undefined) : def.component;
  if (kind === "part" && (component === undefined || isHxName(component))) return no(cx, `${at}/part`, `part names one of the app's own components in its catalog (${Object.keys(cx.cat.components).filter((n) => !isHxName(n)).join(", ") || "none"}); Ouro HX's are blocks of their own.`);
  if (component && !own(cx.cat.components, component)) return no(cx, `${at}/${kind}`, `renders as ${component}, which this catalog doesn't hold, so nothing would draw it.`);
  for (const key of Object.keys(b)) if (key !== kind && !FLUID_BLOCK_MODS.includes(key) && !def.mods.includes(key)) cx.problems.push({ path: `${at}/${key}`, message: `${kind} has no ${key}; it takes ${[...FLUID_BLOCK_MODS, ...def.mods].join(", ")}.` });
  for (const need of def.needs ?? []) if (b[need] === undefined) cx.problems.push({ path: `${at}/${need}`, message: `${kind} needs ${need}.` });
  const out         = { kind, at, props: {} };
  if (b.id !== undefined) {
    if (typeof b.id !== "string" || !ID.test(b.id)) cx.problems.push({ path: `${at}/id`, message: "An id starts with a letter and holds letters, digits, - and _, and is never constructor or prototype." });
    else if (cx.ids.has(b.id)) cx.problems.push({ path: `${at}/id`, message: `${b.id} is also the id at ${cx.ids.get(b.id)}; an id names one block or view.` });
    else {
      cx.ids.set(b.id, at);
      out.id = b.id;
    }
  }
  out.when = parseCond(b.when, `${at}/when`, cx);
  out.label = parseTpl(b.label, `${at}/label`, cx);
  // Literal props: checked against the catalog's own spec, so a value its renderers don't draw is refused here.
  const spec = component ? own(cx.cat.components, component) : undefined;
  for (const [mod, prop] of Object.entries(LITERAL_PROPS)) {
    if (!def.mods.includes(mod) || b[mod] === undefined) continue;
    const t = spec && own(spec.props, prop)?.type;
    const v = b[mod];
    const ok = t?.kind === "enum" ? typeof v === "string" && t.values.includes(v) : t?.kind === "boolean" ? typeof v === "boolean" : t?.kind === "level" ? v === 1 || v === 2 || v === 3 : false;
    if (!ok) cx.problems.push({ path: `${at}/${mod}`, message: `${mod} is ${t?.kind === "enum" ? `one of ${t.values.join(", ")}` : t?.kind === "level" ? "1, 2 or 3" : "true or false"}.` });
    else out.props[prop] = v        ;
  }
  const flag = (mod        ) => {
    if (b[mod] !== undefined && typeof b[mod] !== "boolean") cx.problems.push({ path: `${at}/${mod}`, message: `${mod} is true or false.` });
    return b[mod] === true;
  };
  const value = b[kind];
  const here = `${at}/${kind}`;
  switch (kind) {
    case "card":
    case "column":
    case "row":
      if (kind !== "card") out.props.direction = kind === "row" ? "horizontal" : "vertical";
      out.children = compileBlocks(value, here, cx);
      break;
    case "heading":
    case "text":
    case "badge":
    case "alert":
      out.text = parseTpl(value, here, cx);
      if (kind === "text" && flag("muted")) out.props.tone = "muted";
      if (kind === "alert") out.detail = parseTpl(b.detail, `${at}/detail`, cx);
      break;
    case "image":
      if (typeof value !== "string") cx.problems.push({ path: here, message: "image is the picture's https URL, or a reference to one." });
      else out.url = parseVal(value, here, cx);
      out.alt = parseTpl(b.alt, `${at}/alt`, cx);
      break;
    case "list":
      if (typeof value === "string") {
        out.source = parseSource(value, here, cx);
        out.itemTpl = parseTpl(b.item ?? "{.}", `${at}/item`, { ...cx, item: true });
      } else if (Array.isArray(value)) {
        if (b.item !== undefined) cx.problems.push({ path: `${at}/item`, message: "item formats a list read from a reference; this list is written out." });
        out.items = value.map((t, i) => parseTpl(t, `${here}/${i}`, cx) ?? []);
      } else cx.problems.push({ path: here, message: "list is a list of text, or a reference to a list with item saying how each reads." });
      break;
    case "terms":
      if (!Array.isArray(value) || !value.every((p) => Array.isArray(p) && p.length === 2)) cx.problems.push({ path: here, message: "terms is a list of [term, detail] pairs of text." });
      else out.terms = (value            ).map((p, i) => [parseTpl(p[0], `${here}/${i}/0`, cx) ?? [], parseTpl(p[1], `${here}/${i}/1`, cx) ?? []]);
      break;
    case "separator":
      if (value !== true) cx.problems.push({ path: here, message: "separator is true." });
      break;
    case "field":
    case "check":
    case "choose": {
      out.text = parseTpl(value, here, cx);
      out.hint = parseTpl(b.hint, `${at}/hint`, cx);
      if (kind === "field" && flag("number")) out.props.type = "number";
      const bind = b.bind;
      const wants            = kind === "check" ? "flag" : "text";
      if (typeof bind !== "string") {
        if (bind !== undefined) cx.problems.push({ path: `${at}/bind`, message: "bind is @state or a pointer into the app's data, such as /servings." });
        break;
      }
      if (bind.startsWith("@")) {
        const type = own(cx.states, bind.slice(1));
        if (type !== wants || (kind === "field" && out.props.type === "number")) cx.problems.push({ path: `${at}/bind`, message: `${kind} writes ${kind === "field" && out.props.type === "number" ? "a number, which only a data pointer holds" : `${wants === "flag" ? "true or false" : "text"}`}; ${bind} is ${type ? `a ${type} state` : "no state of this program"}.` });
        else out.bind = `${FLUID_STATE_ROOT}/${bind.slice(1)}`;
      } else if (!isDataPointer(bind) || bind.startsWith(`${FLUID_STATE_ROOT}/`) || bind === FLUID_STATE_ROOT || bind === "/" || bind.split("/").some((s) => s.startsWith("@"))) cx.problems.push({ path: `${at}/bind`, message: `bind is @state or a fixed pointer into the app's data, such as /servings, never under ${FLUID_STATE_ROOT} and never naming __proto__, constructor or prototype.` });
      else out.bind = bind;
      if (kind === "choose") {
        if (typeof b.options === "string") {
          out.source = parseSource(b.options, `${at}/options`, cx);
          out.itemTpl = [{ ref: { kind: "item", segs: [] } }];
        } else if (Array.isArray(b.options)) out.items = b.options.map((t, i) => parseTpl(t, `${at}/options/${i}`, cx) ?? []);
        else if (b.options !== undefined) cx.problems.push({ path: `${at}/options`, message: "options is a list of text, or a reference to one." });
      }
      break;
    }
    case "button":
      out.text = parseTpl(value, here, cx);
      if (typeof b.on !== "string" || !(cx.events.has(b.on) || b.on === FLUID_BACK)) cx.problems.push({ path: `${at}/on`, message: `${JSON.stringify(b.on)} is not one of this program's events: ${[...cx.events].join(", ") || "none"}.` });
      else out.on = b.on;
      out.with = parseVal(b.with, `${at}/with`, cx);
      if (flag("primary")) out.props.emphasis = "primary";
      out.current = parseCond(b.current, `${at}/current`, cx);
      break;
    case "action": {
      const a = typeof value === "string" ? own(cx.cat.actions, value) : undefined;
      if (!a || typeof value !== "string") {
        cx.problems.push({ path: here, message: `${JSON.stringify(value)} is not one of the app's actions: ${Object.keys(cx.cat.actions).join(", ") || "none"}.` });
        break;
      }
      out.action = value;
      if (flag("primary")) out.props.emphasis = "primary";
      const input = b.input ?? {};
      if (!isObj(input)) cx.problems.push({ path: `${at}/input`, message: "input is an object of the action's fields." });
      else if (a.personOnly && Object.keys(input).length) cx.problems.push({ path: `${at}/input`, message: a.personOnly.refusal.summary, refusal: a.personOnly.refusal });
      else {
        out.input = parseInput(cx, `${at}/input`, value, a, input       );
      }
      break;
    }
    case "part": {
      const spec = own(cx.cat.components, component ) ;
      out.part = component ;
      const given = b.props ?? {};
      if (!isObj(given)) {
        cx.problems.push({ path: `${at}/props`, message: "props is an object of the part's props." });
        break;
      }
      out.partProps = [];
      for (const [key, p] of Object.entries(spec.props)) {
        const v = own(given, key)                    ;
        const where = `${at}/props/${ptrEscape(key)}`;
        if (p.type.kind === "children") continue;
        if (v === undefined) {
          if (p.required) cx.problems.push({ path: where, message: `${component} needs ${key}: ${p.description}` });
          continue;
        }
        const t = p.type;
        if (t.kind === "string") {
          const tpl = parseTpl(v, where, cx);
          if (tpl) out.partProps.push([key, { tpl }]);
        } else if (t.kind === "boolean") {
          if (typeof v === "boolean") out.partProps.push([key, { val: { lit: v } }]);
          else {
            const cond = parseCond(v, where, cx);
            if (cond) out.partProps.push([key, { cond }]);
          }
        } else if ((t.kind === "strings" || t.kind === "terms") && typeof v === "string") {
          const val = parseSource(v, where, cx);
          if (val) out.partProps.push([key, { val }]);
        } else if (t.kind === "strings" && Array.isArray(v)) out.partProps.push([key, { tpls: v.map((x, i) => parseTpl(x, `${where}/${i}`, cx) ?? []) }]);
        else {
          const fault = partLiteralFault(t, v);
          if (fault) cx.problems.push({ path: where, message: `${component}'s ${key} ${fault}; got ${JSON.stringify(v)}.` });
          else out.partProps.push([key, { val: { lit: v } }]);
        }
      }
      for (const key of Object.keys(given)) if (!own(spec.props, key) || spec.props[key] .type.kind === "children") cx.problems.push({ path: `${at}/props/${ptrEscape(key)}`, message: `${component} has no prop ${key}${spec.props[key]?.type.kind === "children" ? "; its children are the part's children" : ""}.` });
      const holds = Object.values(spec.props).some((p) => p.type.kind === "children");
      if (b.children !== undefined) {
        if (!holds) cx.problems.push({ path: `${at}/children`, message: `${component} has no children.` });
        else out.children = compileBlocks(b.children, `${at}/children`, cx);
      }
      break;
    }
    case "for": {
      if (typeof value !== "string") cx.problems.push({ path: here, message: "for is a reference to a list." });
      else out.source = parseSource(value, here, cx);
      const inner           = { ...cx, item: true };
      out.where = parseCond(b.where, `${at}/where`, inner);
      out.sort = parseVal(b.sort, `${at}/sort`, inner);
      out.key = parseVal(b.key, `${at}/key`, inner);
      if (b.take !== undefined) {
        if (typeof b.take !== "number" || !Number.isInteger(b.take) || b.take < 1) cx.problems.push({ path: `${at}/take`, message: "take is a whole number from 1." });
        else out.take = b.take;
      }
      out.children = compileBlocks(b.each, `${at}/each`, inner);
      if (b.empty !== undefined) out.empty = compileBlocks(b.empty, `${at}/empty`, cx);
      break;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------------------------------------------

            
                                                     
                                                                                    
                                                             
                                                    
                                

/** Each step, and what it works on: the kinds of state, a view, or the view the person came from. */
const FLUID_STEPS                                                                   = {
  set: ["text", "flag", "index"],
  toggle: ["flag"],
  next: ["index"],
  prev: ["index"],
  start: ["timer"],
  pause: ["timer"],
  stop: ["timer"],
  peek: "view",
  go: "view",
  back: "back",
};

function compileSteps(v      , at        , cx     , views                     )          {
  if (!Array.isArray(v)) {
    cx.problems.push({ path: at, message: "An event is a list of steps." });
    return [];
  }
  const out          = [];
  v.forEach((s, i) => {
    const here = `${at}/${i}`;
    const ops = isObj(s) ? Object.keys(s).filter((k) => Object.hasOwn(FLUID_STEPS, k)) : [];
    if (!isObj(s) || ops.length !== 1) return void cx.problems.push({ path: here, message: `A step is an object with one of ${Object.keys(FLUID_STEPS).join(", ")}.` });
    const op = ops[0] ;
    const allowed = op === "set" ? ["to"] : op === "start" ? ["seconds"] : [];
    for (const key of Object.keys(s)) if (key !== op && key !== "when" && !allowed.includes(key)) cx.problems.push({ path: `${here}/${key}`, message: `${op} has no ${key}.` });
    const when = parseCond(s.when, `${here}/when`, cx);
    const target = s[op];
    const kind = FLUID_STEPS[op] ;
    if (kind === "back") {
      if (target !== true) cx.problems.push({ path: `${here}/back`, message: "back is true." });
      return void out.push(when ? { op: "back", when } : { op: "back" });
    }
    if (kind === "view") {
      if (typeof target !== "string" || !views.has(target)) return void cx.problems.push({ path: `${here}/${op}`, message: `${JSON.stringify(target)} is not one of this program's views: ${[...views].join(", ")}.` });
      return void out.push({ op: op                 , view: target, ...(when ? { when } : {}) });
    }
    const type = typeof target === "string" ? own(cx.states, target) : undefined;
    if (typeof target !== "string" || !type || !kind.includes(type)) return void cx.problems.push({ path: `${here}/${op}`, message: `${op} works on ${kind.map((k) => (k === "index" ? "an index" : `a ${k}`)).join(" or ")} state; ${JSON.stringify(target)} is ${type ? (type === "index" ? "an index" : `a ${type}`) : "no state of this program"}.` });
    if (op === "set") {
      if (s.to === undefined) return void cx.problems.push({ path: `${here}/to`, message: "set needs to: a value or a reference." });
      const to = parseVal(s.to, `${here}/to`, cx);
      if (to) out.push({ op, name: target, to, ...(when ? { when } : {}) });
    } else if (op === "start") {
      const seconds = parseVal(s.seconds, `${here}/seconds`, cx);
      out.push({ op, name: target, ...(seconds ? { seconds } : {}), ...(when ? { when } : {}) });
    } else out.push({ op: op                                                 , name: target, ...(when ? { when } : {}) });
  });
  return out;
}

// ---------------------------------------------------------------------------------------------------------------
// Lowering a program
// ---------------------------------------------------------------------------------------------------------------

/** A program lowered and checked against a catalog: what `renderFluid` and `pressFluid` run. Opaque to callers. */
                                
                            
                                 
                                                       
                                                  
                                                  
                                                     
                                                     
                                                                                              
 

/**
 * Lowers a program against an app's catalog, when the app builds or live, with the same checks: every block, state,
 * reference, event, view and action, each against what the catalog and the program hold. It gives the lowered program,
 * or every problem with its path in the program, and nothing that can run. ViewButton joins the catalog (`fluidCatalog`).
 */
function compileFluid(cat         , program         )                                                          {
  if (!isObj(cat) || typeof cat.catalogId !== "string" || !isObj(cat.components) || !isObj(cat.actions)) {
    return { problems: [{ path: "/catalog", message: "Expected a loaded catalog. Fix: pass the A2UI catalog JSON through loadCatalog before compileFluid." }] };
  }
  const catalogProblems = agentCatalogProblems(cat);
  if (catalogProblems.length) return { problems: catalogProblems };
  const shape = 'A program is { "fluid": 1, "start": view, "views": { view: [blocks] }, "state"?: { name: { type: start } }, "on"?: { event: [steps] } }.';
  if (!isObj(program)) return { problems: [{ path: "", message: shape }] };
  const deep = tooDeep(program);
  if (deep) return { problems: [deep] };
  const big = tooBig(program);
  if (big) return { problems: [big] };
  const problems                 = [];
  if (program.rev !== undefined && typeof program.rev !== "string") problems.push({ path: "/rev", message: "rev is text." });
  for (const key of Object.keys(program)) if (!["fluid", "rev", "start", "views", "state", "on", "reads"].includes(key)) problems.push({ path: `/${ptrEscape(key)}`, message: `A program has no ${key}. ${shape}` });
  if (program.fluid !== FLUID_VERSION) problems.push({ path: "/fluid", message: `fluid is ${FLUID_VERSION}, the version of the program format this core reads.` });
  const full = fluidCatalog(cat);
  const states                            = {};
  const starts                       = {};
  const indexSources                       = {};
  const stateDecls = program.state ?? {};
  if (!isObj(stateDecls)) problems.push({ path: "/state", message: "state is an object of { name: { type: start } }." });
  else
    for (const [name, decl] of Object.entries(stateDecls)) {
      const at = `/state/${ptrEscape(name)}`;
      const types = isObj(decl) ? Object.keys(decl) : [];
      const type = types[0]                         ;
      if (!NAME.test(name)) problems.push({ path: at, message: "A state's name starts with a lower-case letter and holds letters and digits, and is never constructor or prototype." });
      else if (!isObj(decl) || types.length !== 1 || !STATE_TYPES.includes(type )) problems.push({ path: at, message: 'A state is one of {"text": "" or null}, {"flag": false}, {"index": "/a/list"} or {"timer": null}.' });
      else {
        const start = decl[type ]        ;
        const ok = type === "text" ? typeof start === "string" || start === null : type === "flag" ? typeof start === "boolean" : type === "index" ? typeof start === "string" && isRefText(start) : start === null;
        if (!ok) problems.push({ path: `${at}/${type}`, message: type === "text" ? "A text state starts as text or null." : type === "flag" ? "A flag state starts true or false." : type === "index" ? "An index state names its list, such as /recipe/steps." : "A timer state starts null." });
        else {
          states[name] = type ;
          starts[name] = type === "index" ? 0 : start;
          if (type === "index") indexSources[name] = start;
        }
      }
    }
  const views = isObj(program.views) ? program.views : {};
  if (!isObj(program.views) || !Object.keys(program.views).length) problems.push({ path: "/views", message: "views is an object of at least one { view: [blocks] }." });
  const viewNames = new Set(Object.keys(views));
  if (typeof program.start !== "string" || !viewNames.has(program.start)) problems.push({ path: "/start", message: `start is one of the program's views: ${[...viewNames].join(", ") || "none"}.` });
  const on = program.on ?? {};
  if (!isObj(on)) problems.push({ path: "/on", message: "on is an object of { event: [steps] }." });
  const eventNames = new Set(isObj(on) ? Object.keys(on) : []);
  const base      = { problems, states, item: false, value: false };
  const indexes                      = {};
  // An index's list may turn on a text or flag state, never on an index or a timer, so reading one never loops.
  const listStates = Object.fromEntries(Object.entries(states).filter(([, t]) => t === "text" || t === "flag"));
  for (const [name, source] of Object.entries(indexSources)) {
    const v = parseVal(source, `/state/${ptrEscape(name)}/index`, { ...base, states: listStates });
    if (v) indexes[name] = v;
  }
  const ids = new Map                ([[FLUID_ROOT, "the surface's own root"]]);
  for (const v of viewNames) {
    if (ids.has(v)) problems.push({ path: `/views/${ptrEscape(v)}`, message: `${v} is the surface's own root; give the view another name.` });
    if (!ID.test(v)) problems.push({ path: `/views/${ptrEscape(v)}`, message: "A view's name starts with a letter and holds letters, digits, - and _, and is never constructor or prototype." });
    ids.set(v, `/views/${ptrEscape(v)}`);
  }
  const bx           = { ...base, cat: full, events: eventNames, ids, count: { blocks: 0 } };
  const compiled                           = {};
  for (const [v, blocks] of Object.entries(views)) compiled[v] = compileBlocks(blocks        , `/views/${ptrEscape(v)}`, bx);
  const reads                                      = [];
  const readDecls = program.reads ?? {};
  if (!isObj(readDecls)) problems.push({ path: "/reads", message: "reads is an object of { pointer: { action, input? } }." });
  else
    for (const [pointer, r] of Object.entries(readDecls)) {
      const at = `/reads/${ptrEscape(pointer)}`;
      const a = isObj(r) && typeof r.action === "string" ? own(full.actions, r.action) : undefined;
      if (!isDataPointer(pointer) || pointer === "/" || pointer === FLUID_STATE_ROOT || pointer.startsWith(`${FLUID_STATE_ROOT}/`)) problems.push({ path: at, message: `A read writes at a pointer into the app's data, such as /transcript, never / or under ${FLUID_STATE_ROOT}.` });
      else if (!isObj(r) || Object.keys(r).some((k) => k !== "action" && k !== "input") || (r.input !== undefined && !isObj(r.input))) problems.push({ path: at, message: "A read is { action, input? }." });
      else if (!a) problems.push({ path: `${at}/action`, message: `${JSON.stringify(r.action)} is not one of the app's actions: ${Object.keys(full.actions).join(", ") || "none"}.` });
      else if (a.consent !== "read") problems.push({ path: `${at}/action`, message: `${r.action} is a ${a.consent} action; a surface reads only by an action whose consent is read, and changes nothing by reading.` });
      else {
        reads.push([pointer, r.action          , parseInput(base, `${at}/input`, r.action          , a, (r.input ?? {})       )]);
      }
    }
  const events                          = {};
  if (isObj(on))
    for (const [e, steps] of Object.entries(on)) {
      if (!NAME.test(e)) problems.push({ path: `/on/${ptrEscape(e)}`, message: "An event's name starts with a lower-case letter and holds letters and digits, and is never constructor or prototype." });
      events[e] = compileSteps(steps        , `/on/${ptrEscape(e)}`, { ...base, value: true }, viewNames);
    }
  if (problems.length) return { problems };
  return { fluid: { catalog: full, program: structuredClone(program)                           , states, starts, indexes, views: compiled, events, reads } };
}

/** The problem with a program or a patch nested past FLUID_MAX_DEPTH, where it first does, or undefined. */
function tooDeep(v         )                           {
  const at = tooNestedAt(v, "", MAX_NESTING - FLUID_MAX_DEPTH);
  return at === undefined ? undefined : { path: at, message: `This value is more than ${FLUID_MAX_DEPTH} lists and objects deep; a program or a patch nests less.` };
}

/** The problem with a program or a patch over FLUID_MAX_BYTES as UTF-8 JSON, or undefined. */
function tooBig(v         )                           {
  const bytes = utf8Length(JSON.stringify(v));
  return bytes > FLUID_MAX_BYTES ? { path: "", message: `This is ${bytes} bytes of JSON; a program or a patch is at most ${FLUID_MAX_BYTES}.` } : undefined;
}

// ---------------------------------------------------------------------------------------------------------------
// Running a program
// ---------------------------------------------------------------------------------------------------------------

/** A run at the program's start: every state at its start value, on the start view. */
function startRun(f               )           {
  return { values: structuredClone(f.starts)                            , stack: [{ view: f.program.start }] };
}

                 
             
                
              
              
               
 

const timerLeft = (t                  , now        )                => {
  if (!isObj(t)) return null;
  if (typeof t.endsAt === "number") return Math.max(0, Math.ceil((t.endsAt - now) / 1000));
  if (typeof t.left === "number") return t.left;
  return null;
};

function listAt(f               , name        , s       )         {
  const src = own(f.indexes, name);
  const list = src ? evalVal(f, src, s) : undefined;
  return Array.isArray(list) ? list : [];
}

/** An index as it reads now: within its list, from 0. */
function indexNow(f               , name        , s       )         {
  const count = listAt(f, name, s).length;
  const v = s.run.values[name];
  const n = typeof v === "number" && Number.isInteger(v) ? v : 0;
  return Math.max(0, Math.min(n, count - 1));
}

function stateValue(f               , name        , prop        , s       )                   {
  const type = f.states[name];
  const v = s.run.values[name];
  if (type === "index") {
    const count = listAt(f, name, s).length;
    const n = indexNow(f, name, s);
    return prop === "n" ? n + 1 : prop === "count" ? count : prop === "first" ? n === 0 : prop === "last" ? n >= count - 1 : n;
  }
  if (type === "timer") {
    const left = timerLeft(v, s.now);
    const paused = isObj(v) && typeof v.left === "number";
    if (prop === "running") return left !== null && left > 0 && !paused;
    if (prop === "paused") return paused;
    if (prop === "done") return left === 0;
    return left;
  }
  return v;
}

function segText(f               , seg     , s       )         {
  return typeof seg === "string" ? seg : asText(stateValue(f, seg.state, "", s));
}

function evalRef(f               , r     , s       )                   {
  if (r.kind === "value") return s.value ?? null;
  if (r.kind === "state") return stateValue(f, r.name, r.prop, s);
  const pointer = r.segs.map((g) => `/${ptrEscape(segText(f, g, s))}`).join("");
  return getPointer(r.kind === "item" ? (s.item ?? null) : s.data, pointer);
}

const evalVal = (f               , v     , s       )                   => ("lit" in v ? v.lit : evalRef(f, v.ref, s));

const clock = (v                  )         => {
  if (typeof v !== "number" || !Number.isFinite(v)) return "";
  const total = Math.max(0, Math.round(v));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const sec = String(total % 60).padStart(2, "0");
  return h ? `${h}:${String(m).padStart(2, "0")}:${sec}` : `${m}:${sec}`;
};

function evalTpl(f               , t     , s       )         {
  return t.map((p) => (typeof p === "string" ? p : p.fmt === "clock" ? clock(evalRef(f, p.ref, s)) : p.fmt === "count" ? String(((v) => (Array.isArray(v) ? v.length : 0))(evalRef(f, p.ref, s))) : asText(evalRef(f, p.ref, s)))).join("");
}

const truthy = (v                  )          => !(v === undefined || v === null || v === false || v === "" || v === 0 || (Array.isArray(v) && v.length === 0));

function evalCond(f               , c      , s       )          {
  if ("truthy" in c) return truthy(evalRef(f, c.truthy, s)) !== (c.not === true);
  if ("c" in c) return !evalCond(f, c.c, s);
  if ("cs" in c) return c.op === "all" ? c.cs.every((x) => evalCond(f, x, s)) : c.cs.some((x) => evalCond(f, x, s));
  const a = evalVal(f, c.a, s);
  const b = evalVal(f, c.b, s);
  if (c.op === "eq") return sameJson(a ?? null, b ?? null);
  if (Array.isArray(a)) return a.some((x) => sameJson(x, b ?? null));
  return asText(a).toLowerCase().includes(asText(b).toLowerCase());
}

/** Sorts numbers by value, then everything else by its text, code unit by code unit, so every kit sorts alike. */
function compareSort(a                  , b                  )         {
  if (typeof a === "number" && typeof b === "number") return a - b;
  if (typeof a === "number") return -1;
  if (typeof b === "number") return 1;
  const x = asText(a);
  const y = asText(b);
  return x < y ? -1 : x > y ? 1 : 0;
}

const keyPart = (k        ) => k.replace(/~/g, "~0").replace(/\./g, "~1");

                    
                   
                
                           
 

/**
 * The list a for, a list or a choose reads: nothing yet when its reference holds nothing (data still to arrive), and a
 * problem, never an empty list, when it holds something that isn't a list.
 */
function listOf(rx          , b        , s       )         {
  const v = b.source ? evalVal(rx.f, b.source, s) : undefined;
  if (v === undefined || v === null) return [];
  if (Array.isArray(v)) return v;
  rx.problems.push({ path: `${b.at}/${b.kind === "choose" ? "options" : b.kind}`, message: `reads ${JSON.stringify(v).slice(0, 80)}, which is not a list.` });
  return [];
}

function renderBlocks(rx          , blocks                   , s       , parent        , suffix        )                 {
  const nodes                 = [];
  blocks.forEach((b, i) => {
    if (rx.problems.length) return;
    if (b.when && !evalCond(rx.f, b.when, s)) return;
    const id = b.id !== undefined ? `${b.id}${suffix}` : `${parent}.${i}`;
    if (b.kind === "for") {
      const list = listOf(rx, b, s);
      let items = list.map((item, index) => ({ item, index }));
      if (b.where) items = items.filter((it) => evalCond(rx.f, b.where , { ...s, item: it.item }));
      if (b.sort) items = items.map((it) => ({ ...it, by: evalVal(rx.f, b.sort , { ...s, item: it.item }) })).sort((x, y) => compareSort(x.by, y.by) || x.index - y.index);
      if (b.take !== undefined) items = items.slice(0, b.take);
      if (!items.length && b.empty) nodes.push(...renderBlocks(rx, b.empty, s, id, suffix));
      const seen = new Map                ();
      for (const it of items) {
        const raw = b.key ? asText(evalVal(rx.f, b.key, { ...s, item: it.item })) : String(it.index);
        const n = seen.get(raw) ?? 0;
        seen.set(raw, n + 1);
        // Escaping leaves a ~ only before 0 or 1, so ~d and a count never meet an escaped key.
        const key = `${keyPart(raw)}${n ? `~d${n}` : ""}`;
        nodes.push(...renderBlocks(rx, b.children ?? [], { ...s, item: it.item }, `${id}.${key}`, `${suffix}.${key}`));
      }
      return;
    }
    if (++rx.count > FLUID_MAX_NODES) return void rx.problems.push({ path: b.at, message: `This view renders more than ${FLUID_MAX_NODES} nodes; show fewer, such as with take.` });
    const node = renderNode(rx, b, s, id, suffix);
    if (node) nodes.push(node);
  });
  return nodes;
}

function renderNode(rx          , b        , s       , id        , suffix        )                           {
  const f = rx.f;
  const tpl = (t                 ) => (t ? evalTpl(f, t, s) : "");
  const props      = {};
  const component = b.kind === "part" ? b.part  : FLUID_BLOCKS[b.kind].component ;
  let children                 = [];
  switch (b.kind) {
    case "card":
    case "column":
    case "row":
      if (b.kind !== "card") Object.assign(props, { direction: "vertical", gap: "medium" });
      children = renderBlocks(rx, b.children ?? [], s, id, suffix);
      break;
    case "heading":
      Object.assign(props, { text: tpl(b.text), level: 2 });
      break;
    case "text":
      Object.assign(props, { text: tpl(b.text), tone: "default" });
      break;
    case "badge":
      Object.assign(props, { text: tpl(b.text), tone: "neutral" });
      break;
    case "alert":
      Object.assign(props, { title: tpl(b.text), ...(b.detail ? { text: tpl(b.detail) } : {}), tone: "info" });
      break;
    case "image":
      Object.assign(props, { url: asText(b.url ? evalVal(f, b.url, s) : null), description: tpl(b.alt), aspect: "landscape" });
      break;
    case "list": {
      const items = b.items ? b.items.map(tpl) : listOf(rx, b, s).map((item) => evalTpl(f, b.itemTpl ?? [], { ...s, item }));
      Object.assign(props, { items, ordered: false });
      break;
    }
    case "terms":
      props.items = (b.terms ?? []).map(([t, d]) => ({ term: tpl(t), detail: tpl(d) }));
      break;
    case "separator":
      break;
    case "field":
      Object.assign(props, { label: tpl(b.text), value: b.bind , ...(b.hint ? { hint: tpl(b.hint) } : {}), type: "text", multiline: false });
      break;
    case "check":
      Object.assign(props, { label: tpl(b.text), value: b.bind , ...(b.hint ? { hint: tpl(b.hint) } : {}) });
      break;
    case "choose": {
      const options = b.items ? b.items.map(tpl) : listOf(rx, b, s).map((item) => evalTpl(f, b.itemTpl ?? [], { ...s, item }));
      Object.assign(props, { label: tpl(b.text), value: b.bind , options, ...(b.hint ? { hint: tpl(b.hint) } : {}) });
      break;
    }
    case "button": {
      const value = b.with ? evalVal(f, b.with, s) : undefined;
      Object.assign(props, { label: tpl(b.text), event: b.on , ...(value === undefined || value === null ? {} : { value: asText(value) }), emphasis: "secondary", current: b.current ? evalCond(f, b.current, s) : false });
      break;
    }
    case "action": {
      const input = resolveInput(f, b.action , b.input ?? [], s, `${b.at}/input`, rx.problems);
      Object.assign(props, actionButtonProps(f.catalog, b.action , input), { emphasis: "secondary" });
      break;
    }
    case "part":
      for (const [key, p] of b.partProps ?? []) {
        if ("tpl" in p) props[key] = tpl(p.tpl);
        else if ("cond" in p) props[key] = evalCond(f, p.cond, s);
        else if ("tpls" in p) props[key] = p.tpls.map(tpl);
        else {
          const v = evalVal(f, p.val, s);
          if (v !== undefined) props[key] = v;
        }
      }
      children = renderBlocks(rx, b.children ?? [], s, id, suffix);
      break;
    case "for":
      return undefined;
  }
  Object.assign(props, b.props);
  if (b.label) props["@label"] = tpl(b.label);
  return { id, component, props, children };
}

/**
 * An action's input as it stands: each reference read now, a field whose reference holds nothing left out, and every
 * value checked against its field's kind, so no malformed value reaches the app.
 */
function resolveInput(f               , action        , input                                     , s       , at        , problems                )      {
  const out      = {};
  const a = f.catalog.actions[action] ;
  for (const [k, v] of input) {
    const got = evalVal(f, v, s);
    if (got === undefined || got === null) continue;
    const fault = inputFault(a.input[k] , got);
    if (fault) problems.push({ path: `${at}/${ptrEscape(k)}`, message: `${action}'s ${k} ${fault}.` });
    else out[k] = got;
  }
  return out;
}

/** The data model a renderer's fields read and write: the app's data, and the surface's text and flag states under `/@`. */
function modelFor(f               , data      , run          )      {
  const states      = {};
  for (const [name, type] of Object.entries(f.states)) if (type === "text" || type === "flag") states[name] = run.values[name] ?? f.starts[name] ?? null;
  return { ...(isObj(data) ? (data       ) : {}), "@": states };
}

/** A number a value gives: a finite number, or text that reads as one ("60"), else undefined. */
function numberOf(v                  )                     {
  const n = typeof v === "number" ? v : typeof v === "string" && v.trim() !== "" ? Number(v) : Number.NaN;
  return Number.isFinite(n) ? n : undefined;
}

const nowProblem = (now         )                 => (typeof now === "number" && Number.isSafeInteger(now) ? [] : [{ path: "/now", message: "now is whole milliseconds since the epoch." }]);

/**
 * Every problem with a run against its program: it is what startRun, pressFluid and carryRun give, each state's value
 * of its type and the views the program's, at most FLUID_MAX_STACK deep. A run a host kept is checked before it runs, so
 * a malformed one is refused rather than drawn; carryRun mends one from an older program.
 */
function runProblems(f               , run         )                 {
  if (!isObj(run) || !isObj(run.values) || !Array.isArray(run.stack) || Object.keys(run).some((k) => k !== "values" && k !== "stack")) return [{ path: "", message: "A run is { values, stack }. Fix: startRun, or carryRun to mend one." }];
  const problems                 = [];
  const stack = run.stack             ;
  if (stack.length < 1 || stack.length > FLUID_MAX_STACK) problems.push({ path: "/stack", message: `A run's stack holds 1 to ${FLUID_MAX_STACK} views; this one holds ${stack.length}.` });
  stack.forEach((fr, i) => {
    if (!frameFits(f, fr) || Object.keys(fr          ).some((k) => !["view", "focus", "anchor"].includes(k)) || ((fr       ).focus !== undefined && typeof (fr       ).focus !== "string") || ((fr       ).anchor !== undefined && typeof (fr       ).anchor !== "string")) problems.push({ path: `/stack/${i}`, message: `A frame is { view, focus?, anchor? }, its view one of this program's: ${Object.keys(f.views).join(", ")}.` });
  });
  const values = run.values       ;
  for (const key of Object.keys(values)) if (!Object.hasOwn(f.states, key)) problems.push({ path: `/values/${ptrEscape(key)}`, message: `${key} is no state of this program. Fix: carryRun.` });
  for (const [name, type] of Object.entries(f.states)) {
    const v = values[name];
    if (!valueFits(type, v)) problems.push({ path: `/values/${ptrEscape(name)}`, message: `${name} is ${type === "text" ? "text or null" : type === "flag" ? "true or false" : type === "index" ? "a whole number from 0" : "null, { endsAt } in whole milliseconds, or { left } in whole seconds above 0"}.` });
  }
  return problems;
}

/** Whether a value is one a state of this type holds: text or null, true or false, a whole number from 0, or a timer. */
function valueFits(type           , v         )          {
  if (type === "text") return typeof v === "string" || v === null;
  if (type === "flag") return typeof v === "boolean";
  if (type === "index") return Number.isSafeInteger(v) && (v          ) >= 0;
  if (v === null) return true;
  if (!isObj(v) || Object.keys(v).length !== 1) return false;
  // Own keys only: a value with another prototype never passes on a key it inherits.
  if (Object.hasOwn(v, "endsAt")) return Number.isSafeInteger(v.endsAt);
  return Object.hasOwn(v, "left") && Number.isSafeInteger(v.left) && (v.left          ) > 0;
}

/** Whether a frame names one of this program's views: the part of a frame carryRun can keep. */
const frameFits = (f               , fr         )                               => isObj(fr) && typeof fr.view === "string" && Object.hasOwn(f.views, fr.view);

/** Every problem with what a call was given: the time, the run, and data no deeper than MAX_NESTING. */
function givenProblems(f               , data      , run          , now        )                 {
  const deep = tooNestedAt(data, "/data");
  return [...nowProblem(now), ...runProblems(f, run).map((p) => ({ ...p, path: `/run${p.path}` })), ...(deep === undefined ? [] : [{ path: deep, message: `The data is more than ${MAX_NESTING} lists and objects deep.` }])];
}

/**
 * What the person sees now: the tree of the view they are on, checked against the catalog (`validateTree`); the data
 * model its fields read and write; and `wakeAt`, the time the tree next changes by itself (a running timer's next
 * second), when it does. Or every problem, and nothing to draw.
 */
function renderFluid(f               , data      , run          , now        )                                                                                    {
  const bad = givenProblems(f, data, run, now);
  if (bad.length) return { problems: bad };
  const frame = run.stack.at(-1) ;
  const blocks = f.views[frame.view] ;
  const rx           = { f, count: 1, problems: [] };
  const s        = { data, run, now };
  const children = renderBlocks(rx, blocks, s, frame.view, "");
  if (rx.problems.length) return { problems: rx.problems };
  // The root keeps one id while the view changes, so a renderer that applies updates can follow a peek (updateBetween).
  const view               = { id: frame.view, component: "Stack", props: { direction: "vertical", gap: "medium" }, children };
  const tree               = { id: FLUID_ROOT, component: "Stack", props: { direction: "vertical", gap: "medium" }, children: [view] };
  const invalid = validateTree(f.catalog, tree);
  if (invalid.length) return { problems: invalid };
  let wakeAt                    ;
  for (const [name, type] of Object.entries(f.states)) {
    const t = run.values[name];
    if (type !== "timer" || !isObj(t) || typeof t.endsAt !== "number" || t.endsAt <= now) continue;
    const step = (t.endsAt - now) % 1000 || 1000;
    wakeAt = Math.min(wakeAt ?? Infinity, now + step);
  }
  return { tree, data: modelFor(f, data, run), ...(wakeAt === undefined ? {} : { wakeAt }) };
}

/**
 * The reads the host runs for the surface as it stands: for each of the program's `reads`, the pointer it fills, the
 * read action and its input, resolved against the data and the run (so it changes when a state its input reads
 * changes). The surface itself never fetches: the host runs each through its own door for the person, with its own
 * authority, and puts what it gives at the pointer.
 */
function fluidReads(f               , data      , run          , now        )                                                                                           {
  const bad = givenProblems(f, data, run, now);
  if (bad.length) return { problems: bad };
  const s        = { data, run, now };
  const problems                 = [];
  const reads = f.reads.map(([path, action, input]) => ({ path, action, input: resolveInput(f, action, input, s, `/reads/${ptrEscape(path)}/input`, problems) }));
  return problems.length ? { problems } : { reads };
}

/**
 * What a press does: runs the event's steps in order, each `when` read as the steps before it left the state, and gives
 * the new run, plus `focus` (the id to move focus to) and `anchor` (the id to bring into view) when the view changed. A
 * press never reaches the app. `$back` is the platform's own back, which leaves a peek as a `back` step does. An event
 * the program lacks is a problem, never ignored.
 */
function pressFluid(f               , data      , run          , press            , now        )                                                                                    {
  const bad = givenProblems(f, data, run, now);
  if (bad.length) return { problems: bad };
  if (!isObj(press) || typeof press.on !== "string") return { problems: [{ path: "/on", message: "A press is { on: event, value?, from?, anchor? }." }] };
  for (const key of ["value", "from", "anchor"]         ) if (press[key] !== undefined && typeof press[key] !== "string") return { problems: [{ path: `/${key}`, message: `${key} is text.` }] };
  const steps                      = press.on === FLUID_BACK ? [{ op: "back" }] : own(f.events, press.on);
  if (!steps) return { problems: [{ path: "/on", message: `${JSON.stringify(press.on)} is not one of this program's events: ${Object.keys(f.events).join(", ") || "none"}, or ${FLUID_BACK}.` }] };
  const next           = structuredClone(run);
  let focus                    ;
  let anchor                    ;
  // A press changes all or nothing: a step that can't do what it says refuses the whole press, with the step's path.
  const refuse = (i        , message        ) => ({ problems: [{ path: press.on === FLUID_BACK ? "/on" : `/on/${ptrEscape(press.on)}/${i}`, message }] });
  for (const [i, step] of steps.entries()) {
    const s        = { data, run: next, now, value: press.value ?? null };
    if (step.when && !evalCond(f, step.when, s)) continue;
    const top = next.stack.at(-1) ;
    switch (step.op) {
      case "set": {
        const v = evalVal(f, step.to, s);
        const type = f.states[step.name];
        if (type === "text") next.values[step.name] = v === undefined || v === null ? null : asText(v);
        else if (type === "flag") next.values[step.name] = truthy(v);
        else {
          const n = numberOf(v);
          if (n === undefined || !Number.isInteger(n) || n < 0) return refuse(i, `set ${step.name} takes a whole number from 0; got ${JSON.stringify(v ?? null)}.`);
          next.values[step.name] = Math.max(0, Math.min(n, listAt(f, step.name, s).length - 1));
        }
        break;
      }
      case "toggle":
        next.values[step.name] = next.values[step.name] !== true;
        break;
      case "next":
      case "prev": {
        const count = listAt(f, step.name, s).length;
        next.values[step.name] = Math.max(0, Math.min(indexNow(f, step.name, s) + (step.op === "next" ? 1 : -1), count - 1));
        break;
      }
      case "start": {
        const t = next.values[step.name];
        let endsAt        ;
        if (step.seconds) {
          const given = evalVal(f, step.seconds, s);
          const secs = numberOf(given);
          if (secs === undefined || secs <= 0) return refuse(i, `start ${step.name} takes seconds above 0, as a number or as text such as "60"; got ${JSON.stringify(given ?? null)}.`);
          endsAt = now + Math.round(secs * 1000);
        } else if (isObj(t) && typeof t.left === "number") endsAt = now + t.left * 1000;
        else break;
        // A deadline past what a whole number of milliseconds holds exactly would leave the run malformed.
        if (!Number.isSafeInteger(endsAt)) return refuse(i, `start ${step.name} would end later than a run can hold. Fix: fewer seconds.`);
        next.values[step.name] = { endsAt };
        break;
      }
      case "pause": {
        const left = timerLeft(next.values[step.name], now);
        if (left !== null && left > 0) next.values[step.name] = { left };
        break;
      }
      case "stop":
        next.values[step.name] = null;
        break;
      case "peek":
        if (top.view === step.view) break;
        if (next.stack.length >= FLUID_MAX_STACK) return refuse(i, `peek ${step.view} would go ${FLUID_MAX_STACK + 1} views deep; a person goes back before peeking past ${FLUID_MAX_STACK}.`);
        if (press.from !== undefined) top.focus = press.from;
        else delete top.focus;
        if (press.anchor !== undefined) top.anchor = press.anchor;
        else delete top.anchor;
        next.stack.push({ view: step.view });
        focus = step.view;
        anchor = undefined;
        break;
      case "go":
        if (top.view === step.view) break;
        next.stack[next.stack.length - 1] = { view: step.view };
        focus = step.view;
        anchor = undefined;
        break;
      case "back": {
        if (next.stack.length < 2) break;
        next.stack.pop();
        const back = next.stack.at(-1) ;
        focus = back.focus ?? back.view;
        anchor = back.anchor;
        break;
      }
    }
  }
  return { run: next, ...(focus === undefined ? {} : { focus }), ...(anchor === undefined ? {} : { anchor }) };
}

/**
 * A run after a field wrote `value` at `pointer` in the data model `renderFluid` gave. A write under `/@` sets the text
 * or flag state it names; any other write is the app's data, which the renderer keeps, and leaves the run as it was. A
 * write to a state the program lacks, or of the wrong type, is a problem.
 */
function writeFluid(f               , run          , pointer        , value      )                                                   {
  const bad = runProblems(f, run).map((p) => ({ ...p, path: `/run${p.path}` }));
  if (bad.length) return { problems: bad };
  if (pointer !== FLUID_STATE_ROOT && !pointer.startsWith(`${FLUID_STATE_ROOT}/`)) return { run };
  const name = ptrUnescape(pointer.slice(FLUID_STATE_ROOT.length + 1));
  const type = own(f.states, name);
  if (type !== "text" && type !== "flag") return { problems: [{ path: "/pointer", message: `${pointer} is no text or flag state of this program, so no field writes there.` }] };
  if (type === "flag" ? typeof value !== "boolean" : value !== null && typeof value !== "string") return { problems: [{ path: "/value", message: `${name} is ${type === "flag" ? "true or false" : "text or null"}.` }] };
  return { run: { ...structuredClone(run), values: { ...structuredClone(run.values), [name]: value } } };
}

/**
 * A run carried to a new lowering of its program, as a live patch gives: each value whose state keeps its name and
 * type stays, a new state starts at its start value, a removed one goes, and the person stays on each view that is
 * still there (the start view when none is).
 */
function carryRun(f               , run         )           {
  const given = isObj(run) && isObj(run.values) ? run.values : {};
  const values                           = {};
  for (const [name, type] of Object.entries(f.states)) {
    const v = own(given, name);
    values[name] = structuredClone((valueFits(type, v) ? v : f.starts[name])        );
  }
  // Each frame keeps its view, and its focus and anchor only where they are text, so the run it gives is well formed.
  const frames = isObj(run) && Array.isArray(run.stack) ? (run.stack             ) : [];
  const stack = frames
    .filter((fr) => frameFits(f, fr))
    .slice(-FLUID_MAX_STACK)
    .map((fr) => ({ view: fr.view, ...(typeof fr.focus === "string" ? { focus: fr.focus } : {}), ...(typeof fr.anchor === "string" ? { anchor: fr.anchor } : {}) }));
  return { values, stack: stack.length ? stack : [{ view: f.program.start }] };
}

// ---------------------------------------------------------------------------------------------------------------
// Live edits
// ---------------------------------------------------------------------------------------------------------------

/**
 * A program after a patch (`FluidPatch`), or every problem and no change: views, states and events by name, then each
 * of `blocks` by id. A block id the program lacks is a problem, never ignored. Lower the result with compileFluid,
 * then carry the run over with carryRun.
 */
function patchFluid(program              , patch         )                                                           {
  const shape = "A patch is { base?, rev?, start?, state?, views?, on?, reads?, blocks? }: each by name or id, and null removes.";
  if (!isObj(patch)) return { problems: [{ path: "", message: shape }] };
  const deep = tooDeep(patch);
  if (deep) return { problems: [deep] };
  const big = tooBig(patch);
  if (big) return { problems: [big] };
  const problems                 = [];
  const next = structuredClone(program)                                                                       ;
  for (const key of Object.keys(patch)) if (!["base", "rev", "start", "state", "views", "on", "blocks", "reads"].includes(key)) problems.push({ path: `/${ptrEscape(key)}`, message: `A patch has no ${key}. ${shape}` });
  if ((program.rev !== undefined || patch.base !== undefined) && patch.base !== program.rev) problems.push({ path: "/base", message: program.rev === undefined ? `This patch is to ${JSON.stringify(patch.base)}, and the program has no revision, so it was written for another one. Fix: patch the program as it is now, without base.` : `This patch is to ${JSON.stringify(patch.base ?? null)}, and the program is at ${JSON.stringify(program.rev)}; patch the program as it is now.` });
  if (patch.rev !== undefined) {
    if (typeof patch.rev !== "string") problems.push({ path: "/rev", message: "rev is text." });
    else next.rev = patch.rev;
  }
  if (patch.start !== undefined) next.start = patch.start        ;
  for (const part of ["state", "views", "on", "reads"]         ) {
    const edits = patch[part];
    if (edits === undefined) continue;
    if (!isObj(edits)) {
      problems.push({ path: `/${part}`, message: `${part} is an object by name; null removes one.` });
      continue;
    }
    const target = (isObj(next[part]) ? next[part] : {})       ;
    for (const [name, v] of Object.entries(edits)) {
      if (!isSafePointer(`/${name}`)) problems.push({ path: `/${part}/${ptrEscape(name)}`, message: "A name is never __proto__, constructor or prototype." });
      else if (v === null) delete target[name];
      else target[name] = v        ;
    }
    next[part] = target;
  }
  const blocks = patch.blocks;
  if (blocks !== undefined) {
    if (!isObj(blocks)) problems.push({ path: "/blocks", message: "blocks is an object of { id: block }; null removes one." });
    else
      for (const [id, block] of Object.entries(blocks)) {
        const found = replaceBlock(next.views, id, block        );
        if (!found) problems.push({ path: `/blocks/${ptrEscape(id)}`, message: `${JSON.stringify(id)} is no block's id in the program; replace a block it has, or the block that should hold this one.` });
      }
  }
  return problems.length ? { problems } : { program: next                            };
}

/** Replaces, or with null removes, the block with this id in any view; false when no block has it. */
function replaceBlock(views     , id        , by      )          {
  const walk = (list        )          => {
    for (let i = 0; i < list.length; i++) {
      const b = list[i];
      if (!isObj(b)) continue;
      if (b.id === id) {
        if (by === null) list.splice(i, 1);
        else list[i] = isObj(by) && by.id === undefined ? { ...by, id } : by;
        return true;
      }
      for (const v of Object.values(b)) if (Array.isArray(v) && walk(v)) return true;
    }
    return false;
  };
  return Object.values(views).some((v) => Array.isArray(v) && walk(v));
}

// ---------------------------------------------------------------------------------------------------------------
// Sending what changed
// ---------------------------------------------------------------------------------------------------------------

/**
 * The composed update (`TreeUpdate`) that turns one render into the next, for a renderer that applies Ouro's updates
 * (`applyTreeUpdate`) and runs no program itself: each node whose own props or children's ids changed is replaced, and
 * each top-level data key that changed is set, or deleted with null. A key whose new value is null, which an update can't
 * set apart from deleting it, or the empty key, whose pointer names the whole data model, sends the whole data model. Trees with different roots, or an id twice, have no
 * update by id: a problem says to send the next tree whole.
 */
function updateBetween(prevTree              , prevData     , nextTree              , nextData     )                                                        {
  const twice = (t              , at        )                 => {
    const seen = new Set        ();
    const found                 = [];
    const walk = (n              ) => {
      if (seen.has(n.id)) found.push({ path: at, message: `${JSON.stringify(n.id)} names more than one node, so no update can name it. Fix: send the tree whole.` });
      seen.add(n.id);
      n.children.forEach(walk);
    };
    walk(t);
    return found;
  };
  const problems = [...twice(prevTree, "/prevTree"), ...twice(nextTree, "/nextTree")];
  if (prevTree.id !== nextTree.id) problems.push({ path: "/nextTree/id", message: `The trees have different roots, ${JSON.stringify(prevTree.id)} and ${JSON.stringify(nextTree.id)}, so no update turns one into the other. Fix: send the next tree whole.` });
  if (problems.length) return { problems };
  const nodes                 = [];
  const kids = (n              ) => n.children.map((c) => [c.id, c.component]        );
  const visit = (a              , b              ) => {
    if (a.component !== b.component || !sameJson(a.props, b.props) || !sameJson(kids(a), kids(b))) return void nodes.push(structuredClone(b));
    a.children.forEach((c, i) => visit(c, b.children[i] ));
  };
  visit(prevTree, nextTree);
  const keys = [...new Set([...Object.keys(prevData), ...Object.keys(nextData)])].filter((k) => !sameJson(prevData[k], nextData[k]));
  // An update writes null as deleting, and the pointer of an empty key, "/", as the whole data model: either sends it whole.
  const whole = keys.some((k) => k === "" || (Object.hasOwn(nextData, k) && nextData[k] === null));
  const data = whole ? [{ path: "/", value: structuredClone(nextData)         }] : keys.map((k) => ({ path: `/${ptrEscape(k)}`, value: Object.hasOwn(nextData, k) ? structuredClone(nextData[k] ) : null }));
  return { update: { ...(nodes.length ? { nodes } : {}), ...(data.length ? { data } : {}) } };
}

root.OuroFluid = Object.freeze({ COMPOSED_VERSION, COMPONENTS, INPUT_COMPONENTS, ACTION_BUTTON, VIEW_BUTTON, pressOf, agentCatalogProblems, componentsFor, localComponentProblems, agentPressProblem, machineIdIn, nameWords, nameProblems, nameFault, isBinding, isSafePointer, isDataPointer, getPointer, setPointer, asText, actionButtonProps, isObj, own, MAX_NESTING, tooNestedAt, tooNested, writeTooNested, validateTree, PRESS_ORIGINS, resolveButton, personPress, treeUpdateProblems, applyTreeUpdate, MCP_APP_MIME, mcpAppResource, mcpAppToolMeta, mcpAppTreeResult, mcpAppTreeUpdateResult, A2UI_VERSION, HX_CATALOG_ID, EXTENSION, ACTION_EXTENSION, MAX_DEPTH, MAX_NODES, MAX_SIZE, loadCatalog, functionCallProblem, validateMessages, applyMessages, resolveSurface, resolveMessages, actionMessage, mcpAppToolResult, FLUID_VERSION, FLUID_BACK, FLUID_MAX_NODES, FLUID_MAX_BLOCKS, FLUID_MAX_STACK, FLUID_MAX_BYTES, FLUID_MAX_DEPTH, FLUID_STATE_ROOT, FLUID_ROOT, fluidCatalog, FLUID_BLOCKS, FLUID_BLOCK_MODS, FLUID_STEPS, compileFluid, startRun, runProblems, renderFluid, fluidReads, pressFluid, writeFluid, carryRun, patchFluid, updateBetween });
})(globalThis);
