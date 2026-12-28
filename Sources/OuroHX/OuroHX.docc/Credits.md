# Credits

Where each piece came from.

## Overview

Ouro HX for Apple was pulled out of two apps that shipped it first:

- [Spoonjoy](https://github.com/spoonjoy/spoonjoy-apple): motion and Reduce Motion, the haptic table, WCAG contrast,
  the tabletop layout and fold choice, and the Duo request-file protocol (in OuroHXTesting).
- [Anyhoo](https://github.com/ourostack/anyhoo): the four-way adaptive colour, readable labels, the book spread,
  the hinge observer and spine shadow.
- Both: the glass and pill buttons, the empty state and the banner (<doc:Components> says which piece came
  from where).
- Both: `devicehub.swift`, byte-identical in each, is now `ouro-devicehub`.

The tokens are [ouro-ui-core](https://github.com/ourostack/ouro-ui-core)'s, from the release that [core-provenance.json](https://github.com/ourostack/ouro-ui-apple/blob/main/core-provenance.json) names as `coreTag`.
