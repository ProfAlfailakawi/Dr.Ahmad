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
const live = read('apple/ios/App/DrWidgets/DrListenLiveActivity.swift');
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
  for (const name of ['DrLiveBackIntent', 'DrLiveForwardIntent']) {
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
  assert.deepEqual(declared, ['anchor', 'chapter', 'duration', 'english', 'hasNext', 'kuwaiti', 'loading', 'playing', 'position', 'title']);
});
