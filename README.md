# Soak

**Hold something up to your Mac and get its colour. No camera.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-121010) ![Swift](https://img.shields.io/badge/Swift-Metal%20%2B%20SwiftUI-F2542D) ![No dependencies](https://img.shields.io/badge/dependencies-none-121010) [![MIT licence](https://img.shields.io/badge/licence-MIT-F2542D)](LICENSE)

Soak lights the object with your screen, reads what bounces back with the light sensor beside the camera, and pours that colour down the display like wet paint. The hex code is on your clipboard before the paint settles. It does not use the camera, asks for no permissions, and nothing leaves your Mac.

| Orange | Ruby | Teal |
| --- | --- | --- |
| ![Orange paint pouring from the notch](docs/orange.gif) | ![Ruby paint pouring from the notch](docs/ruby.gif) | ![Teal paint pouring from the notch](docs/teal.gif) |

These were drawn by the app itself with pretend objects (`--render`).

## What's in it

- **Measured twice.** The screen flashes red, green and blue, then white. Soak works out the colour from the first three together and again from the white, and averages the two. A black frame on each side cancels the light in your room. Dark things get a second round.
- **White paper calibration.** Hold up a blank sheet once. After that Soak knows light orange from dark orange.
- **It knows when you moved.** Red, green and blue have to add up to white. If they do not, it asks for another go.
- **A name for every colour.** Around 250 plain ones, like Butterscotch and Bottle Green. It can say them out loud, which helps if you are colour blind.
- **Match two things.** See how close two colours are, as a percentage and as Delta E.
- **A library.** Every colour is kept. Save them as CSS, JSON or Adobe swatches. They also appear as a "Soak" palette in the macOS colour picker, so you can use them in any app.
- **Six formats.** HEX, RGB, HSL, OKLCH, Display P3 and SwiftUI.
- **Its own sound.** Each light has a note, and the pour lands on a chord tuned by the hue.

## Install

You need a MacBook with a True Tone screen, macOS 14 or later, and Apple's Command Line Tools:

```bash
xcode-select --install
```

Then get the code:

```bash
git clone https://github.com/Ravi-paribrajak/Color_Identifier_App.git
```

```bash
cd Color_Identifier_App
```

```bash
./build.sh --install
```

That builds Soak, puts it in Applications and opens it.

## Use it

1. The first time, keep the top of the screen clear for one flash, then hold plain white paper flat against the notch.
2. Hold anything else there. Flat against the glass, right over the light, and still for a moment.
3. Take it away, and hold up the next thing.

![The library](docs/library.jpg)

| Key | Does |
| --- | --- |
| Space | Read now, without waiting |
| C | Copy the colour again |
| F | Change the format |
| M | Match with the colour before it |
| L | Library |
| W | Set white again |
| S, V | Sound, voice |
| ? | How it works |
| Esc | Back, or quit |

## Options

Run `build/Soak.app/Contents/MacOS/Soak` with:

| Flag | Does |
| --- | --- |
| `--demo` | Plays a session with pretend objects |
| `--seconds N` | Quits after N seconds |
| `--trace` | Prints every sensor report and decision |
| `--doctor` | Says what your Mac can and cannot do |
| `--self-test` | Runs the tests |
| `--recheck` | Works out saved colours again with the current maths. Add `--save` to keep the result |
| `--render FOLDER` | Saves frames of a pretend session |

## If something is off

- **Colours look too light or too dark.** Press W and set white again, holding the paper the way you hold everything else. Distance changes how much light comes back.
- **Shiny things read too light.** They throw the lamp straight back. Tilt them slightly, or find a matt part.
- **It does not notice the object.** Bring it closer, right over the notch, or press Space.
- **Colours drift in the evening.** Night Shift changes the screen's white. Turn it off or press W.
- **"No colour light sensor found".** Your Mac does not have one that reports colour. `--demo` still works.
- **The flashes.** Soak shows full-screen red, green and blue flashes, about two a second. Skip it if flashing light is a problem for you.

## How it's built

Swift, Metal and SwiftUI, with no packages. macOS uses the light sensor for True Tone. Soak asks the same sensor for its raw colour (CIE XYZ) ten times a second through IOKit calls that Apple does not document, so a future macOS could break it. On screens that can go brighter than white, the lamp uses that extra light.

To tell an object from a passing shadow, the lamp blinks. If the reading drops with it, something is there.

| File | Does |
| --- | --- |
| `Sources/Reader.swift` | Notices objects, runs the lights, works out the colour |
| `Sources/Sensor.swift` | The real light sensor, and a pretend one for tests |
| `Sources/ColorMath.swift` | Colour spaces, formats, Delta E |
| `Sources/Names.swift` | The colour names |
| `Sources/Shader.swift` | The lamp and the liquid |
| `Sources/Renderer.swift` | Metal and the full-screen surface |
| `Sources/Stage.swift` | Turns events into picture, words and sound |
| `Sources/Overlay.swift` | Everything with text |
| `Sources/Sound.swift` | Sound, made from sine waves and noise |
| `Sources/Library.swift` | Saved colours and export |
| `Sources/Offline.swift` | Renders sessions without a window |

## Work on it

```bash
./build.sh --run
```

```bash
build/Soak.app/Contents/MacOS/Soak --self-test
```

```bash
./tools/docs.sh
```

The last one redraws the pictures in this README and needs `ffmpeg`.

I have only run it on a 14-inch MacBook Pro with an M4.

## Help out

Issues and pull requests are welcome. The most useful things right now:

- **Try it on another Mac.** Run `build/Soak.app/Contents/MacOS/Soak --doctor` and open an issue with your model and what it printed.
- **Send a colour it got wrong.** Say what the object was, its real hex code if you know it, and what Soak said.
- **Add colour names.** They are one per line in `Sources/Names.swift`.

Run `--self-test` before you open a pull request.

## Credits

The idea of reading colour with the screen and the light sensor came from a short video of another Mac app. The code, the visuals and the sound here are my own. The typeface is Bricolage Grotesque, under the [SIL Open Font Licence](Resources/OFL.txt).

## Licence

MIT. Built by Ravi Paribrajak. More builds on [YouTube](https://www.youtube.com/@Ravi_Paribrajak), [Instagram](https://www.instagram.com/ravi_paribrajakk/) and [GitHub](https://github.com/Ravi-paribrajak).
