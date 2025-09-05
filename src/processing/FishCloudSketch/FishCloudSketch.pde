// Fish Cloud - Processing renderer for Metal boids (GPU computes, CPU renders)

import java.io.*;
import java.util.*;

float[] positions;
int boidCount = 512;
int W = 960, H = 640;
Process metalProc;
Thread readerThread;
volatile boolean running = true;
volatile int lastFrame = -1;
int dbgCounter = 0;
volatile long lastUpdateMs = 0;
boolean metalStarted = false;

void settings() {
  String wEnv = System.getenv("FC_WIDTH");
  String hEnv = System.getenv("FC_HEIGHT");
  if (wEnv != null) W = max(1, Integer.parseInt(wEnv));
  if (hEnv != null) H = max(1, Integer.parseInt(hEnv));
  size(W, H, P2D);
}

void setup() {
  println("[FishCloud] setup start");
  surface.setTitle("Fish Cloud - Metal Boids");
  frameRate(60);

  String countEnv = System.getenv("FC_BOID_COUNT");
  if (countEnv != null) boidCount = max(1, Integer.parseInt(countEnv));
  positions = new float[boidCount * 2];

  // Seed some positions until the first GPU frame arrives
  randomizePositions();

  // Always use the Metal runner for simulation
  startMetalRunner();
  println("[FishCloud] setup done");
}

void draw() {
  background(0);
  // POINTS uses stroke color/weight (not fill)
  stroke(255);
  strokeWeight(2);
  // Render as small discs for visibility
  noStroke();
  fill(255);
  boolean stale = (System.currentTimeMillis() - lastUpdateMs) > 1000; // no data for >1s

  for (int i = 0; i < boidCount; i++) {
    float x = positions[i * 2];
    float y = positions[i * 2 + 1];
    ellipse(x, y, 3, 3);
  }

  // HUD
  fill(255);
  text(String.format("fps: %.1f  boids: %d  frame: %d", frameRate, boidCount, lastFrame), 10, 20);
  if (stale) {
    fill(255, 0, 0);
    text("No data from Metal (1s+)", 10, 40);
  }

  if ((dbgCounter++ % 60) == 0) {
    float x0 = positions.length >= 2 ? positions[0] : -1;
    float y0 = positions.length >= 2 ? positions[1] : -1;
    long since = System.currentTimeMillis() - lastUpdateMs;
    println("[FishCloud] draw tick, frame=" + frameCount + ", boids=" + boidCount + ", stale=" + (since>1000) + ", p0=(" + x0 + "," + y0 + ")");
  }
}

void exit() {
  running = false;
  if (readerThread != null) {
    try { readerThread.join(500); } catch (InterruptedException ie) {}
  }
  if (metalProc != null) metalProc.destroy();
  super.exit();
}

void startMetalRunner() {
  try {
    // Resolve boids_metal path
    String override = System.getenv("FC_BOIDS_BIN");
    String bin;
    if (override != null && override.length() > 0) {
      bin = override;
    } else {
      File here = new File(sketchPath(""));
      File root = here.getParentFile().getParentFile().getParentFile(); // repo root
      bin = new File(new File(root, "bin"), "boids_metal").getAbsolutePath();
    }
    println("[FishCloud] Launching Metal runner: " + bin);
    File f = new File(bin);
    if (!f.exists() || !f.canExecute()) {
      println("[FishCloud] Metal runner missing or not executable: " + bin);
    }
    ProcessBuilder pb = new ProcessBuilder(bin);
    // Inherit current environment (to pass FC_* values)
    pb.redirectErrorStream(true);
    metalProc = pb.start();
    metalStarted = true;

    InputStream is = metalProc.getInputStream();
    BufferedReader br = new BufferedReader(new InputStreamReader(is));
    readerThread = new Thread(() -> readLoop(br));
    readerThread.setDaemon(true);
    readerThread.start();
  } catch (IOException e) {
    println("Failed to start Metal runner: " + e);
    println("Tip: set FC_BOIDS_BIN to absolute path of boids_metal");
    println("[FishCloud] Metal runner not available; rendering seed positions only");
  }
}

void readLoop(BufferedReader br) {
  String line;
  try {
    while (running && (line = br.readLine()) != null) {
      if (!line.startsWith("frame ")) {
        // Surface any diagnostics from the Metal runner
        System.out.println("[Metal] " + line);
        continue;
      }
      // header: frame <index> <count>
      String[] parts = line.split(" ");
      if (parts.length < 3) continue;
      int idx = Integer.parseInt(parts[1]);
      int count = Integer.parseInt(parts[2]);
      lastFrame = idx;
      if (count != boidCount) {
        boidCount = count;
        positions = new float[boidCount * 2];
        randomizePositions();
      }
      // next line contains pairs
      String data = br.readLine();
      if (data == null) break;
      String[] nums = data.trim().split("\\s+");
      int expected = boidCount * 2;
      if (nums.length < expected) {
        System.out.println("[FishCloud] data line too short: got=" + nums.length + " expected=" + expected);
        continue;
      }
      for (int i = 0; i < expected; i++) {
        positions[i] = parseFloat(nums[i]);
      }
      lastUpdateMs = System.currentTimeMillis();
      if ((idx % 60) == 0 && expected >= 2) {
        System.out.println("[FishCloud] parsed frame=" + idx + " p0=(" + positions[0] + "," + positions[1] + ")");
      }
    }
  } catch (Exception e) {
    println("Metal reader error: " + e);
  } finally {
    metalProc = null;
  }
}

void randomizePositions() {
  for (int i = 0; i < boidCount; i++) {
    int ix = i * 2;
    positions[ix] = random(width);
    positions[ix + 1] = random(height);
  }
}

void keyPressed() {
  if (key == 'r' || key == 'R') {
    randomizePositions();
  }
}
