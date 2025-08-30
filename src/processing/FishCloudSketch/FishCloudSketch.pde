// Fish Cloud - Audio-reactive swarm (Processing prototype based on concept)
import processing.sound.*;

int WIDTH = 1280;
int HEIGHT = 720;

// Audio (mic preferred if available; falls back to synthetic)
AudioIn mic;
Amplitude amp;
AudioState audio = new AudioState();
OscBands oscBands;
float ampLevel = 0.0; // convenience mirror
float ampSmooth = 0.0;
float audioGain = 1.0; // adjustable via env AUDIO_GAIN
boolean micEnabled = false;
boolean oscEnabled = false;

// External (UDP) feed from Metal sender
import java.net.*;
import java.nio.*;
DatagramSocket udpSocket;
boolean externalEnabled = false;
int udpPort = 5005;
float externalScale = 1.0;
// External display buffer (complete frames only)
volatile float[] displayPoints; // flattened xyz
volatile int displayCount = 0;
PShape externalCloud;
int externalCloudCount = 0;
int lastFrameId = -1;
int lastRecvAtMs = 0;
// Accumulators for chunked frames (FCP2)
float[] accPoints;
int accFrameId = -1;
int accTotalCount = 0;
int accExpectedChunks = 0;
int accReceivedChunks = 0;
boolean[] accChunkSeen;

// Swarm
Swarm swarm;
SceneManager scenes;
boolean showHUD = true;

void settings() {
  size(WIDTH, HEIGHT, P3D);
  smooth(4);
}

void setup() {
  surface.setTitle("Fish Cloud - Swarm Prototype");
  frameRate(30);
  background(0);
  setupAudio();
  setupExternal();
  int internalN = 800;
  try {
    String envN = System.getenv("INTERNAL_N");
    if (envN != null) internalN = Integer.parseInt(envN.trim());
  } catch (Exception e) {}
  swarm = new Swarm(internalN, 420);
  scenes = new SceneManager();
}

void draw() {
  background(0);
  updateAudio();

  // Camera (screen-edge boundary prefers no rotation)
  translate(width/2, height/2, 0);

  if (externalFresh() && displayPoints != null && displayCount > 0) {
    // External points from Metal → draw immediate for reliability
    float[] buf = displayPoints;
    int count = displayCount;
    stroke(200, 220, 255, 220);
    strokeWeight(3);
    beginShape(POINTS);
    float sx = 1.0, sy = 1.0;
    // Auto-scale external coordinates (assume sender HALF_W/H)
    String hw = System.getenv("HALF_W");
    String hh = System.getenv("HALF_H");
    float hwe = (hw!=null)? Float.parseFloat(hw) : 640;
    float hhe = (hh!=null)? Float.parseFloat(hh) : 360;
    sx = (width * 0.5f) / max(1.0f, hwe);
    sy = (height * 0.5f) / max(1.0f, hhe);
    for (int i = 0; i < count; i++) {
      int idx = i * 3;
      vertex(buf[idx]*externalScale*sx, buf[idx+1]*externalScale*sy, buf[idx+2]*externalScale);
    }
    endShape();
  } else {
    // Internal CPU swarm
    SceneParams p = scenes.current();
    p.applyAudio(audio);
    swarm.update(p);
    swarm.draw();
  }

  // HUD
  if (showHUD) {
    hint(DISABLE_DEPTH_TEST);
    camera();
    fill(255);
    String sceneName = externalFresh() ? "External" : scenes.current().name;
    int nDisplay = externalFresh() ? displayCount : swarm.count();
    text("Scene: " + sceneName + "  amp:" + nf(ampLevel, 1, 3) +
         "  N:" + nDisplay, 20, 28);
    String m = (oscEnabled?"osc":(micEnabled?"mic":"synthetic"));
    text("Audio: " + m + " (M mic / O osc)  gain:" + nf(audioGain,1,2), 20, 46);
    int age = (lastRecvAtMs==0)? -1 : (millis() - lastRecvAtMs);
    text("External(UDP): " + (externalEnabled?"on":"off") + " (E)  port:" + udpPort +
         "  last:" + (lastFrameId>=0? str(lastFrameId):"-") + " (" + age + "ms)" +
         (accExpectedChunks>0? "  chunks:"+accReceivedChunks+"/"+accExpectedChunks : ""), 20, 64);
    text("Keys: 1-4 scenes, H HUD, R reset, M/O audio, E external", 20, 82);
    hint(ENABLE_DEPTH_TEST);
  }
}

void setupAudio() {
  try { micEnabled = "1".equals(System.getenv("AUDIO_MIC")); } catch (Exception e) {}
  try { oscEnabled = "1".equals(System.getenv("AUDIO_OSC")); } catch (Exception e) {}
  try {
    String g = System.getenv("AUDIO_GAIN");
    if (g != null) audioGain = max(0.1, float(g));
  } catch (Exception e) { }
  if (micEnabled) tryInitMic();
  if (oscEnabled) tryInitOsc();
  if (!micEnabled && !oscEnabled) println("[audio] Using synthetic amplitude");
}

void updateAudio() {
  if (micEnabled && amp != null) {
    float v = amp.analyze() * audioGain;
    if (v < 0.02) v = 0; // noise gate
    ampSmooth = lerp(ampSmooth, v, 0.25);
    audio.amp = constrain(ampSmooth * 2.0, 0, 1);
  } else {
    audio.amp = (sin(frameCount * 0.05) * 0.5 + 0.5) * 0.6;
  }
  if (!oscEnabled) {
    // If no OSC, mirror amp to bands for a coherent default
    audio.hi = audio.mid = audio.low = audio.amp;
  }
  ampLevel = audio.amp; // mirror for HUD
}

void keyPressed() {
  if (key == 'h' || key == 'H') showHUD = !showHUD;
  if (key == 'r' || key == 'R') swarm.reset();
  if (key == '1') scenes.set(0);
  if (key == '2') scenes.set(1);
  if (key == '3') scenes.set(2);
  if (key == '4') scenes.set(3);
  if (key == 'm' || key == 'M') { micEnabled = !micEnabled; if (micEnabled && amp == null) tryInitMic(); }
  if (key == 'o' || key == 'O') { oscEnabled = !oscEnabled; if (oscEnabled && oscBands == null) tryInitOsc(); }
  if (key == 'e' || key == 'E') { externalEnabled = !externalEnabled; if (externalEnabled && udpSocket == null) startUdpReceiver(); }
}

void tryInitMic() {
  try {
    mic = new AudioIn(this, 0);
    mic.start();
    amp = new Amplitude(this);
    amp.input(mic);
    println("[audio] Microphone input enabled");
  } catch (Exception e) {
    println("[audio] Mic init failed, fallback to synthetic: " + e.getMessage());
    micEnabled = false;
  }
}

void tryInitOsc() {
  try {
    int p = 8000;
    String ep = System.getenv("OSC_PORT");
    if (ep != null) p = int(ep);
    oscBands = new OscBands(audio, p);
    println("[audio] OSC mode enabled on port " + p);
  } catch (Exception e) {
    println("[audio] OSC init failed: " + e.getMessage());
    oscEnabled = false;
  }
}

void oscEvent(OscMessage m) {
  if (oscBands != null) oscBands.handle(m);
}

void setupExternal() {
  try {
    String envPort = System.getenv("PORT");
    if (envPort != null) udpPort = Integer.parseInt(envPort.trim());
  } catch (Exception e) {}
  try {
    String esc = System.getenv("EXTERNAL_SCALE");
    if (esc != null) externalScale = Float.parseFloat(esc);
  } catch (Exception e) {}
  // Auto-start if AUDIO_OSC disabled and we want external feed from env
  try {
    String ext = System.getenv("EXTERNAL_UDP");
    if ("1".equals(ext)) { externalEnabled = true; startUdpReceiver(); }
  } catch (Exception e) {}
}

void startUdpReceiver() {
  try {
    udpSocket = new DatagramSocket(udpPort);
    udpSocket.setSoTimeout(0);
    Thread t = new Thread(new Runnable() {
      public void run() {
        byte[] buf = new byte[65507];
        DatagramPacket p = new DatagramPacket(buf, buf.length);
        println("[udp] Listening on port " + udpPort);
        while (true) {
          try {
            udpSocket.receive(p);
            parsePacket(buf, p.getLength());
          } catch (Exception e) {
            println("[udp] recv error: " + e.getMessage());
          }
        }
      }
    });
    t.setDaemon(true);
    t.start();
  } catch (Exception e) { println("[udp] init error: " + e.getMessage()); }
}

void parsePacket(byte[] data, int len) {
  if (len < 12) return;
  ByteBuffer bb = ByteBuffer.wrap(data, 0, len).order(ByteOrder.LITTLE_ENDIAN);
  int magic = bb.getInt();
  if (magic == 0x31504346) { // FCP1 legacy
    if (len < 12) return;
    int count = bb.getInt();
    int frameId = bb.getInt();
    int expected = 12 + count * 12;
    if (count <= 0 || expected > len) return;
    if (frameId <= lastFrameId) return;
    float[] pts = new float[count * 3];
    for (int i = 0; i < count; i++) {
      pts[i*3]   = bb.getFloat();
      pts[i*3+1] = bb.getFloat();
      pts[i*3+2] = bb.getFloat();
    }
    displayPoints = pts;
    displayCount = count;
    lastFrameId = frameId;
    lastRecvAtMs = millis();
  } else if (magic == 0x32504346) { // FCP2
    if (len < 28) return;
    int version = bb.getInt();
    int frameId = bb.getInt();
    int totalCount = bb.getInt();
    int startIndex = bb.getInt();
    int count = bb.getInt();
    int chunkIndex = bb.getShort() & 0xffff;
    int chunkCount = bb.getShort() & 0xffff;
    int expected = 28 + count * 12;
    if (version != 2 || totalCount <= 0 || count <= 0 || expected > len) return;
    // Initialize accumulator for new frame
    if (frameId != accFrameId) {
      accFrameId = frameId;
      accTotalCount = totalCount;
      accExpectedChunks = chunkCount;
      accReceivedChunks = 0;
      accPoints = new float[totalCount * 3];
      accChunkSeen = new boolean[chunkCount];
    }
    if ((startIndex + count) * 3 > accPoints.length) return;
    for (int i = 0; i < count; i++) {
      int dst = (startIndex + i) * 3;
      accPoints[dst]   = bb.getFloat();
      accPoints[dst+1] = bb.getFloat();
      accPoints[dst+2] = bb.getFloat();
    }
    if (!accChunkSeen[chunkIndex]) { accChunkSeen[chunkIndex] = true; accReceivedChunks++; }
    lastRecvAtMs = millis();
    if (accReceivedChunks == accExpectedChunks) {
      displayPoints = accPoints;
      displayCount = accTotalCount;
      lastFrameId = accFrameId;
    }
  } else if (magic == 0x33504346) { // FCP3
    if (len < 40) return;
    int version = bb.getInt();
    int sessionId = bb.getInt();
    int frameId = bb.getInt();
    int totalCount = bb.getInt();
    int startIndex = bb.getInt();
    int count = bb.getInt();
    int chunkIndex = bb.getShort() & 0xffff;
    int chunkCount = bb.getShort() & 0xffff;
    int checksum = bb.getInt();
    int expected = 40 + count * 12;
    if (version != 3 || totalCount <= 0 || count <= 0 || expected > len) return;
    // Initialize accumulator for new frame or new session
    if (frameId != accFrameId) {
      accFrameId = frameId;
      accTotalCount = totalCount;
      accExpectedChunks = chunkCount;
      accReceivedChunks = 0;
      accPoints = new float[totalCount * 3];
      accChunkSeen = new boolean[chunkCount];
    }
    if ((startIndex + count) * 3 > accPoints.length) {
      println("[udp] FCP3 bounds error start+count:" + startIndex + "+" + count + " len3=" + (accPoints.length/3));
      return;
    }
    // Read payload
    float[] tmp = new float[count*3];
    for (int i = 0; i < count; i++) {
      int off = i*3;
      tmp[off]   = bb.getFloat();
      tmp[off+1] = bb.getFloat();
      tmp[off+2] = bb.getFloat();
    }
    // Verify checksum (xor over u32 payload)
    ByteBuffer vb = ByteBuffer.allocate(count*12).order(ByteOrder.LITTLE_ENDIAN);
    for (int i=0;i<count*3;i++) vb.putFloat(tmp[i]);
    int calc = 0;
    IntBuffer ib = vb.rewind().order(ByteOrder.LITTLE_ENDIAN).asIntBuffer();
    for (int qi=0; qi<ib.capacity(); qi++) calc ^= ib.get(qi);
    if (calc != checksum) {
      println("[udp] FCP3 checksum mismatch frame=" + frameId + " chunk=" + chunkIndex + "/" + chunkCount);
      return;
    }
    // Copy into accumulator
    for (int i = 0; i < count; i++) {
      int dst = (startIndex + i) * 3;
      int off = i*3;
      accPoints[dst]   = tmp[off];
      accPoints[dst+1] = tmp[off+1];
      accPoints[dst+2] = tmp[off+2];
    }
    if (!accChunkSeen[chunkIndex]) { accChunkSeen[chunkIndex] = true; accReceivedChunks++; }
    lastRecvAtMs = millis();
    if (accReceivedChunks == accExpectedChunks) {
      displayPoints = accPoints;
      displayCount = accTotalCount;
      lastFrameId = accFrameId;
    }
  } else {
    return;
  }
}

void updateExternalCloud() {
  float[] buf = displayPoints;
  int count = displayCount;
  if (buf == null || count <= 0) return;
  if (externalCloud == null || externalCloudCount != count) {
    externalCloud = createShape();
    externalCloud.beginShape(POINTS);
    externalCloud.noFill();
    externalCloud.stroke(200, 220, 255, 220);
    externalCloud.strokeWeight(3);
    for (int i = 0; i < count; i++) externalCloud.vertex(0,0,0);
    externalCloud.endShape();
    externalCloudCount = count;
  }
  for (int i = 0; i < count; i++) {
    int idx = i * 3;
    externalCloud.setVertex(i, buf[idx], buf[idx+1], buf[idx+2]);
  }
}

boolean externalFresh() {
  if (!externalEnabled || displayCount <= 0) return false;
  int ageMs = (lastRecvAtMs==0)? 9999 : (millis() - lastRecvAtMs);
  // Consider fresh if we saw data within 1000 ms (tolerate hiccups)
  return ageMs <= 1000;
}
