// Fish Cloud - OSC/Mic/Synthetic audio-reactive swarm
import processing.sound.*;
import oscP5.*;
import netP5.*;

enum AUDIO_MODE { SYNTH, MIC, OSC }
AUDIO_MODE mode = AUDIO_MODE.SYNTH;

int WIDTH = 1280;
int HEIGHT = 720;

AudioIn mic;
Amplitude amp;
AudioState audio = new AudioState();
OscBands oscBands;
float ampLevel = 0.0; // convenience mirror
float ampSmooth = 0.0;
float audioGain = 1.0; // adjustable via env AUDIO_GAIN
boolean useAudio = false; // true when mic or osc is active

Swarm swarm;
SceneManager scenes;
boolean showHUD = true;

void settings() {
  size(WIDTH, HEIGHT, P3D);
  smooth(4);
}

void setup() {
  surface.setTitle("Fish Cloud - OSC Swarm");
  frameRate(30);
  background(0);
  setupAudio();
  swarm = new Swarm(5000, 420);
  scenes = new SceneManager();
}

void draw() {
  background(0);
  updateAudio();

  translate(width/2, height/2, 0);

  SceneParams p = scenes.current();
  p.applyAudio(audio);
  swarm.update(p);
  swarm.draw();

  if (showHUD) {
    hint(DISABLE_DEPTH_TEST);
    camera();
    fill(255);
    String m = (mode==AUDIO_MODE.MIC?"mic":(mode==AUDIO_MODE.OSC?"osc":"synthetic"));
    text("Scene: " + p.name + "  amp:" + nf(audio.amp, 1, 3) + "  N:" + swarm.count(), 20, 28);
    text("Audio: " + m + " (A toggle)  gain:" + nf(audioGain,1,2), 20, 46);
    hint(ENABLE_DEPTH_TEST);
  }
}

void setupAudio() {
  try {
    String m = System.getenv("AUDIO_MODE");
    if (m != null) {
      m = m.toLowerCase();
      if (m.equals("mic")) mode = AUDIO_MODE.MIC;
      else if (m.equals("osc")) mode = AUDIO_MODE.OSC;
      else mode = AUDIO_MODE.SYNTH;
    }
  } catch (Exception e) { }
  try {
    String g = System.getenv("AUDIO_GAIN");
    if (g != null) audioGain = max(0.1, float(g));
  } catch (Exception e) { }

  if (mode == AUDIO_MODE.MIC) tryInitMic();
  else if (mode == AUDIO_MODE.OSC) tryInitOsc();
  if (!useAudio) println("[audio] Using synthetic amplitude");
}

void updateAudio() {
  if (mode == AUDIO_MODE.MIC && amp != null) {
    float v = amp.analyze() * audioGain;
    if (v < 0.02) v = 0; // noise gate
    ampSmooth = lerp(ampSmooth, v, 0.25);
    audio.amp = constrain(ampSmooth * 2.0, 0, 1);
    audio.hi = audio.mid = audio.low = audio.amp;
    useAudio = true;
  } else if (mode == AUDIO_MODE.OSC) {
    audio.amp = constrain((audio.hi + audio.mid + audio.low) / 3.0, 0, 1);
    useAudio = true;
  } else {
    audio.amp = (sin(frameCount * 0.05) * 0.5 + 0.5) * 0.6;
    audio.hi = 0.6 * (sin(frameCount * 0.07) * 0.5 + 0.5);
    audio.mid = 0.6 * (sin(frameCount * 0.05 + 1.3) * 0.5 + 0.5);
    audio.low = 0.6 * (sin(frameCount * 0.03 + 2.7) * 0.5 + 0.5);
    useAudio = false;
  }
  ampLevel = audio.amp;
}

void keyPressed() {
  if (key == 'h' || key == 'H') showHUD = !showHUD;
  if (key == 'r' || key == 'R') swarm.reset();
  if (key == '1') scenes.set(0);
  if (key == '2') scenes.set(1);
  if (key == '3') scenes.set(2);
  if (key == '4') scenes.set(3);
  if (key == 'a' || key == 'A') {
    if (mode == AUDIO_MODE.SYNTH) { mode = AUDIO_MODE.MIC; tryInitMic(); }
    else if (mode == AUDIO_MODE.MIC) { mode = AUDIO_MODE.OSC; tryInitOsc(); }
    else { mode = AUDIO_MODE.SYNTH; }
  }
}

void tryInitMic() {
  try {
    mic = new AudioIn(this, 0);
    mic.start();
    amp = new Amplitude(this);
    amp.input(mic);
    useAudio = true;
    mode = AUDIO_MODE.MIC;
    println("[audio] Microphone input enabled");
  } catch (Exception e) {
    println("[audio] Mic init failed, fallback to synthetic: " + e.getMessage());
    useAudio = false; mode = AUDIO_MODE.SYNTH;
  }
}

void tryInitOsc() {
  try {
    int p = 8000;
    String ep = System.getenv("OSC_PORT");
    if (ep != null) p = int(ep);
    oscBands = new OscBands(audio, p);
    useAudio = true;
    mode = AUDIO_MODE.OSC;
    println("[audio] OSC mode enabled on port " + p);
  } catch (Exception e) {
    println("[audio] OSC init failed: " + e.getMessage());
    useAudio = false; mode = AUDIO_MODE.SYNTH;
  }
}

void oscEvent(OscMessage m) {
  if (oscBands != null) oscBands.handle(m);
}
