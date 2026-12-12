// Guards for the listening Live Activity (apple/ios, docs/live-activity.md). Reads the Swift sources: no simulator needed.
//  - the card lives on the device: no server path, no push, no token sent anywhere (so no cached state can overwrite a newer one)
//  - the buttons that can start sound adopt AudioPlaybackIntent; none of them speaks or fetches
//  - the views handle stale, Always-On and the small families, never draw a frozen «0:00», and carry no personal field
//  - a card left by a killed run is taken down at launch
//  - apple/LiveActivityKit has not drifted from its manifest
import { strict as assert } from 'node:assert';
import { readFileSync, existsSync } from 'node:fs';
import { test } from 'node:test';
import { manifestOf } from '../apple/LiveActivityKit/verify.mjs';

const read = (p) => readFileSync(new URL(`../${p}`, import.meta.url), 'utf8');
const live = read('apple/ios/App/DrWidgets/DrListenLiveActivity.swift') + read('apple/ios/App/LiveAudio/DrAudioCardViews.swift');
const intents = read('apple/ios/App/Shared/DrLiveIntents.swift');
const shared = read('apple/ios/App/Shared/DrShared.swift');
const controller = read('apple/ios/App/App/Screens/DrLive.swift');

test('the kit matches its manifest', () => {
  assert.equal(manifestOf(new URL('../apple/LiveActivityKit', import.meta.url).pathname), read('apple/LiveActivityKit/MANIFEST.sha256'));
});

test('the card has no server side: no push type, no token sent, no route', () => {
  assert.match(controller, /pushType:\s*nil/);
  assert.doesNotMatch(controller, /pushTokenUpdates|pushToStartToken|URLSession/);
  for (const file of ['server.mjs']) {
    if (existsSync(new URL(`../${file}`, import.meta.url))) assert.doesNotMatch(read(file), /live-activity|liveActivit|pushToStart/i, file);
  }
});

test('play and next adopt AudioPlaybackIntent; every button runs in the app and none speaks', () => {
  assert.match(intents, /struct DrLivePlayPauseIntent: AudioPlaybackIntent, LiveActivityIntent/);
  assert.match(intents, /struct DrLiveNextIntent: AudioPlaybackIntent, LiveActivityIntent/);
  for (const name of ['DrLiveBackIntent', 'DrLiveForwardIntent', 'DrLiveSleepIntent']) {
    assert.match(intents, new RegExp(`struct ${name}: LiveActivityIntent`));
  }
  assert.doesNotMatch(intents + controller, /AVSpeechSynthesizer/);
  assert.match(read('apple/ios/App/App/Info.plist'), /<string>audio<\/string>/);
});

test('a card left by a killed run is taken down at launch, with no network', () => {
  assert.match(read('apple/ios/App/App/AppDelegate.swift'), /DrLive\.shared\.start\(\)/);
  assert.match(controller, /func start\(\)[\s\S]*?reconcile\(\)/);
  assert.match(controller, /willEnterForegroundNotification/);
});

test('the views handle stale, Always-On and small families, and never draw a frozen zero', () => {
  assert.match(live, /isStale/);
  assert.match(live, /isLuminanceReduced/);
  assert.match(live, /liveSmallFamily\(\)/);
  assert.match(live, /liveSpoken\(/);
  assert.match(live, /clockFace\(stale:/);
  assert.doesNotMatch(live, /DrListenState\.clock\(0\)|"0:00"/, 'the clock face decides; a run-out clock is a mark, not «0:00»');
  assert.doesNotMatch(live, /Text\([^\n]*\.font\(\.system\(size:/, 'text follows Dynamic Type, not fixed point sizes');
  assert.match(shared, /case over /);
});

test('the card carries only public listening state', () => {
  const body = shared.slice(shared.indexOf('struct DrListenState'), shared.indexOf('/// `7:05`'));
  const declared = [...body.matchAll(/^    var (\w+): [^{\n]*$/gm)].map((m) => m[1]).sort();
  assert.deepEqual(declared, ['anchor', 'chapter', 'chip', 'duration', 'english', 'finishedAt', 'hasNext', 'kind', 'kuwaiti', 'loading', 'nextAt', 'nextTitle', 'playing', 'position', 'sleepAt', 'sleepAtEnd', 'title']);
});

test('the listening card is fed by three sources and still has no server, no App Group and no alert', () => {
  const card = read('apple/ios/App/LiveAudio/DrAudioCard.swift');
  const webAudio = read('apple/ios/App/App/Screens/DrWebAudio.swift');
  const calm = read('apple/ios/App/App/Screens/DrLiveCalm.swift');
  assert.match(card, /enum DrAudioKind[\s\S]*case listen, article, radio/);
  assert.match(controller, /DrAudioHub\.decide\(/, 'the priority engine decides which one card shows');
  assert.doesNotMatch(controller + webAudio + calm + card, /group\.|suiteName|forSecurityApplicationGroupIdentifier|AlertConfiguration/, 'no App Group and no alert');
  assert.doesNotMatch(webAudio, /URLSession|evaluateJavaScript\([^)]*\\\(/, 'the page is sent fixed words only');
  assert.match(calm, /LiveCalmStore\(prefix: "dr\.live"\)/, 'hide memory, switches and counters stay on the device');
  assert.match(calm, /noteWorthyMoment/, 'the permission question comes at the first worthy moment');
  assert.match(controller, /dismissalPolicy: \.after\(/, 'a finished item lingers, then the system takes it away');
});

test('the page reports through one checked handler and runs fixed commands only', () => {
  const web = read('src/lib/native-audio-card.ts');
  assert.match(web, /nativeAudio/);
  assert.doesNotMatch(web, /fetch\(|XMLHttpRequest|sendBeacon|localStorage/, 'nothing leaves the page but the one native message');
  assert.match(read('apple/ios/App/App/MainViewController.swift'), /DrWebAudio\.shared\.install\(on: webView\)/);
});
