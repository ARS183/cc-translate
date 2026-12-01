---
ai-transparent: "0.1"
level: generated
review: none
tools:
  - "Claude Code (Claude Opus 5.5)"
scope: whole project
---

# AI-Transparent

> Using AI is not a shame. It can be transparent.

## How AI was used

Claude Code (Claude Opus 5.5) wrote all of the code, tests, scripts, and
documentation of this app. Every commit carries a `Co-Authored-By` line naming
the model.

The maintainer came up with the app and decided what it should do. They tested
it on their own Mac and reported the problems that later commits fixed, such as
the Accessibility permission lost on every rebuild and a slow first translation.
They also made the engine decisions, including dropping Google and DeepL in favor
of Apple's on-device translator.

**Review: none.** The maintainer has tested how the app behaves but has not read
the code. Treat it the way you would treat any unreviewed code.

**AI inside the app:** translations are produced at runtime by Apple's on-device
translation model, which runs locally and is not part of this repository.

## Who is accountable

The maintainer of this repository is responsible for what is published here.

## Our pledge

We follow the [AI-Transparent pledge v0.1](https://github.com/ARS183/ai-transparent/blob/main/SPEC.md):

1. **Disclose.** We say plainly how AI was used.
2. **Own it.** A human reviews and is accountable for what we publish.
3. **Respect.** We judge contributions by their quality, not by whether AI
   helped. We never shame or penalize anyone for honest disclosure.
