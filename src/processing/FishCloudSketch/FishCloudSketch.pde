// FishCloudSketch: renders boids positions streamed from Metal runner.
// Falls back to CPU simulation if Metal runner is unavailable.

import java.io.*;
import java.util.*;
import processing.awt.PSurfaceAWT;
import processing.core.PSurface;
import java.awt.Frame;
import processing.opengl.PSurfaceJOGL;
import com.jogamp.newt.opengl.GLWindow;

Process metalProc;
BufferedReader metalOut;

int BOIDS = 512;
float[] positions; // interleaved x,y
float[] velocities; // used in CPU fallback

boolean useMetal = true;
String[] metalCmd;

// Params (env-overridable)
float P_NEIGHBOR_R = 48;
float P_SEPARATION_R = 18;
float P_ALIGN_R = 48;
float P_COHESION_R = 48;
float P_ALIGN_W = 0.05;
float P_COHESION_W = 0.01;
float P_SEPARATION_W = 0.15;
float P_MAX_SPEED = 2.5;
float P_MIN_SPEED = 0.5;
float P_DT = 1.0;
float P_WANDER_W = 0.03;
float P_CROWD_TH = 12;
float P_CROWD_SEP_BOOST = 2.0;
float P_CROWD_PUSH_W = 0.06;
float P_LATERAL_AVOID_W = 0.0;
float P_AVOID_CLUSTER_W = 0.0;

// Fullscreen toggle state
boolean isFullscreen = false;
int initW = 960;
int initH = 640;
boolean isBorderless = true;

// Apply undecorated before the window is shown to avoid hangs (esp. JOGL on macOS)
public PSurface initSurface() {
  PSurface s = super.initSurface();
  try {
    String borderless = orDefault(System.getenv("FC_BORDERLESS"), "1");
    isBorderless = !borderless.equals("0");
    if (!isBorderless) return s;
    if (s instanceof PSurfaceAWT) {
      PSurfaceAWT psurf = (PSurfaceAWT) s;
      PSurfaceAWT.SmoothCanvas canvas = (PSurfaceAWT.SmoothCanvas) psurf.getNative();
      Frame frame = canvas.getFrame();
      frame.setUndecorated(true);
    } else if (s instanceof PSurfaceJOGL) {
      PSurfaceJOGL ps = (PSurfaceJOGL) s;
      GLWindow win = (GLWindow) ps.getNative();
      win.setUndecorated(true);
    }
  } catch (Throwable t) {
    println("[ui] initSurface borderless failed: " + t);
  }
  return s;
}

void settings() {
  // Allow resolution override via env (FC_WIDTH/FC_HEIGHT)
  int w = (int)parseFloat(orDefault(System.getenv("FC_WIDTH"), "960"));
  int h = (int)parseFloat(orDefault(System.getenv("FC_HEIGHT"), "640"));
  size(w, h, P2D);
  smooth(4);
}

void setup() {
  frameRate(60);
  // Optionally hide window chrome (title bar, close/minimize buttons)
  // Default: enabled (set FC_BORDERLESS=0 to keep decorations)
  // Applied early in initSurface(); no runtime toggle for JOGL to avoid hangs.
  String backend = System.getenv("FC_BACKEND");
  if (backend != null && backend.equalsIgnoreCase("cpu")) {
    useMetal = false;
  }

  BOIDS = parseInt(orDefault(System.getenv("FC_BOID_COUNT"), "512"));
  P_NEIGHBOR_R = parseFloat(orDefault(System.getenv("FC_NEIGHBOR_RADIUS"), str(P_NEIGHBOR_R)));
  P_SEPARATION_R = parseFloat(orDefault(System.getenv("FC_SEPARATION_RADIUS"), str(P_SEPARATION_R)));
  P_ALIGN_R = parseFloat(orDefault(System.getenv("FC_ALIGN_RADIUS"), str(P_ALIGN_R)));
  P_COHESION_R = parseFloat(orDefault(System.getenv("FC_COHESION_RADIUS"), str(P_COHESION_R)));
  P_ALIGN_W = parseFloat(orDefault(System.getenv("FC_ALIGN_WEIGHT"), str(P_ALIGN_W)));
  P_COHESION_W = parseFloat(orDefault(System.getenv("FC_COHESION_WEIGHT"), str(P_COHESION_W)));
  P_SEPARATION_W = parseFloat(orDefault(System.getenv("FC_SEPARATION_WEIGHT"), str(P_SEPARATION_W)));
  P_MAX_SPEED = parseFloat(orDefault(System.getenv("FC_MAX_SPEED"), str(P_MAX_SPEED)));
  P_MIN_SPEED = parseFloat(orDefault(System.getenv("FC_MIN_SPEED"), str(P_MIN_SPEED)));
  P_DT = parseFloat(orDefault(System.getenv("FC_DT"), str(P_DT)));
  P_WANDER_W = parseFloat(orDefault(System.getenv("FC_WANDER_WEIGHT"), str(P_WANDER_W)));
  P_CROWD_TH = parseFloat(orDefault(System.getenv("FC_CROWD_THRESHOLD"), str(P_CROWD_TH)));
  P_CROWD_SEP_BOOST = parseFloat(orDefault(System.getenv("FC_CROWD_SEP_BOOST"), str(P_CROWD_SEP_BOOST)));
  P_CROWD_PUSH_W = parseFloat(orDefault(System.getenv("FC_CROWD_PUSH_WEIGHT"), str(P_CROWD_PUSH_W)));
  P_LATERAL_AVOID_W = parseFloat(orDefault(System.getenv("FC_LATERAL_AVOID_WEIGHT"), str(P_LATERAL_AVOID_W)));
  P_AVOID_CLUSTER_W = parseFloat(orDefault(System.getenv("FC_AVOID_CLUSTER_WEIGHT"), str(P_AVOID_CLUSTER_W)));
  positions = new float[BOIDS * 2];
  velocities = new float[BOIDS * 2];
  randomizeCPU();

  // Keep initial window size for restoring from fullscreen
  initW = width;
  initH = height;

  if (useMetal) {
    String root = System.getProperty("user.dir");
    String bin = root + "/bin/boids_metal";
    String metallib = root + "/build/boids.metallib";
    ArrayList<String> cmd = new ArrayList<String>();
    cmd.add(bin);
    cmd.add("--metallib"); cmd.add(metallib);
    cmd.add("--count"); cmd.add(str(BOIDS));
    cmd.add("--width"); cmd.add(str(width));
    cmd.add("--height"); cmd.add(str(height));
    metalCmd = cmd.toArray(new String[0]);
    tryStartMetal();
  }
}

void draw() {
  background(6);
  stroke(240);
  strokeWeight(2);
  noFill();

  boolean updated = false;
  if (metalOut != null) {
    try {
      // Read a full frame: header + data line
      if (metalOut.ready()) {
        String header = metalOut.readLine();
        if (header == null) {
          shutdownMetal();
        } else if (header.startsWith("frame")) {
          String data = metalOut.readLine();
          if (data != null) {
            String[] parts = data.trim().split("\\s+");
            int need = BOIDS * 2;
            if (parts.length >= need) {
              for (int i = 0; i < need; i++) {
                positions[i] = parseFloat(parts[i]);
              }
              updated = true;
            }
          }
        } else {
          // skip unexpected line
        }
      }
    } catch (Exception e) {
      println("[metal] stream error: " + e);
      shutdownMetal();
    }
  }

  if (!updated) {
    // CPU fallback only if Metal is not running
    if (metalOut == null) {
      stepCPU();
    }
  }

  // Render points
  for (int i = 0; i < BOIDS; i++) {
    float x = positions[2*i];
    float y = positions[2*i+1];
    point(x, y);
  }

  // HUD
  fill(180);
  noStroke();
  textSize(12);
  String mode = (metalOut != null) ? "metal" : "cpu";
  text("Boids: " + BOIDS + "  backend: " + mode + "  FPS: " + nf(frameRate, 0, 1), 10, 18);
}

void keyPressed() {
  if (key == 'f' || key == 'F') {
    toggleFullscreen();
  } else if (key == 'b' || key == 'B') {
    // Toggle window decorations at runtime (AWT only). JOGL not supported safely.
    if (surface instanceof PSurfaceAWT) {
      setBorderless(!isBorderless);
    } else {
      println("[ui] 'b' borderless toggle not supported on this renderer");
    }
  }
}

void toggleFullscreen() {
  isFullscreen = !isFullscreen;
  if (isFullscreen) {
    // Go fullscreen by resizing the surface to display size
    surface.setSize(displayWidth, displayHeight);
    surface.setLocation(0, 0);
  } else {
    // Restore to initial window size and center-ish
    surface.setSize(initW, initH);
    int x = max(0, (displayWidth - initW) / 2);
    int y = max(0, (displayHeight - initH) / 2);
    surface.setLocation(x, y);
  }
}

// Toggle window decorations for both AWT and JOGL surfaces
void setBorderless(boolean on) {
  try {
    if (surface instanceof PSurfaceAWT) {
      // AWT path: flip undecorated on the Frame
      PSurfaceAWT psurf = (PSurfaceAWT) surface;
      PSurfaceAWT.SmoothCanvas canvas = (PSurfaceAWT.SmoothCanvas) psurf.getNative();
      Frame frame = canvas.getFrame();
      frame.dispose();
      frame.setUndecorated(on);
      frame.setVisible(true);
    } else if (surface instanceof PSurfaceJOGL) {
      println("[ui] JOGL runtime borderless toggle is unsupported; use FC_BORDERLESS at launch");
    } else {
      println("[ui] borderless unsupported surface: " + surface);
      return;
    }
    isBorderless = on;
  } catch (Throwable t) {
    println("[ui] borderless failed: " + t);
    // Best-effort: keep running with default decorations
  }
}

void tryStartMetal() {
  try {
    metalProc = new ProcessBuilder(metalCmd)
      .redirectError(ProcessBuilder.Redirect.INHERIT)
      .start();
    metalOut = new BufferedReader(new InputStreamReader(metalProc.getInputStream()));
    // Consume first banner line
    metalOut.readLine();
    println("[metal] started: " + join(metalCmd, " "));
  } catch (Exception e) {
    println("[metal] failed: " + e);
    shutdownMetal();
  }
}

void shutdownMetal() {
  try {
    if (metalProc != null) metalProc.destroy();
  } catch (Exception ignore) {}
  metalProc = null;
  metalOut = null;
}

String orDefault(String s, String d) { return (s == null || s.isEmpty()) ? d : s; }

// Simple CPU boids fallback (mirrors kernel behavior coarsely)
void randomizeCPU() {
  for (int i = 0; i < BOIDS; i++) {
    positions[2*i] = random(width);
    positions[2*i+1] = random(height);
    float a = random(TWO_PI);
    velocities[2*i] = cos(a);
    velocities[2*i+1] = sin(a);
  }
}

void stepCPU() {
  float neighborR2 = P_NEIGHBOR_R*P_NEIGHBOR_R;
  float separationR2 = P_SEPARATION_R*P_SEPARATION_R;

  float[] newPos = new float[BOIDS*2];
  float[] newVel = new float[BOIDS*2];

  for (int i = 0; i < BOIDS; i++) {
    float px = positions[2*i], py = positions[2*i+1];
    float vx = velocities[2*i], vy = velocities[2*i+1];
    float svx = 0, svy = 0, spx = 0, spy = 0, srx = 0, sry = 0;
    int c = 0;
    for (int j = 0; j < BOIDS; j++) {
      if (j == i) continue;
      float qx = positions[2*j], qy = positions[2*j+1];
      float dx = qx - px, dy = qy - py;
      float d2 = dx*dx + dy*dy;
      if (d2 < neighborR2) { c++; }
      if (d2 < P_ALIGN_R*P_ALIGN_R) { svx += velocities[2*j]; svy += velocities[2*j+1]; }
      if (d2 < P_COHESION_R*P_COHESION_R) { spx += qx; spy += qy; }
      if (d2 < separationR2 && d2 > 0.0001) {
        float invd = 1.0 / sqrt(d2);
        float invd2 = invd * invd;
        srx -= dx * invd2; sry -= dy * invd2;
      }
    }
    float ax = 0, ay = 0, cx = 0, cy = 0;
    if (c > 0) {
      float inv = 1.0/c;
      ax = (svx*inv - vx);
      ay = (svy*inv - vy);
      cx = (spx*inv - px);
      cy = (spy*inv - py);
      // Overcrowding factor and outward push from local centroid
      float crowd = max((c - P_CROWD_TH) / max(1.0, P_CROWD_TH), 0);
      if (crowd > 0) {
        float ox = px - (spx*inv);
        float oy = py - (spy*inv);
        float len = sqrt(ox*ox + oy*oy) + 1e-6;
        cx += (ox/len) * (P_CROWD_PUSH_W * crowd);
        cy += (oy/len) * (P_CROWD_PUSH_W * crowd);
      }
      // (reverted) no lateral avoid tweaks
    }
    // Wander term (deterministic per frame/boid)
    float r = (float)Math.sin((i*12.9898 + frameCount*78.233));
    r = r * 43758.5453f;
    r = r - floor(r);
    float ang = r * TWO_PI;
    float wx = cos(ang) * P_WANDER_W;
    float wy = sin(ang) * P_WANDER_W;

    float crowd = max((c - P_CROWD_TH) / max(1.0, P_CROWD_TH), 0);
    float sepW = P_SEPARATION_W * (1.0 + P_CROWD_SEP_BOOST * crowd);
    float cohW = P_COHESION_W * (1.0 - 0.5 * crowd);
    float nvx = vx + P_ALIGN_W*ax + cohW*cx + sepW*srx + wx;
    float nvy = vy + P_ALIGN_W*ay + cohW*cy + sepW*sry + wy;
    float spd = sqrt(nvx*nvx + nvy*nvy);
    if (spd > P_MAX_SPEED) { nvx *= P_MAX_SPEED/spd; nvy *= P_MAX_SPEED/spd; spd = P_MAX_SPEED; }
    if (spd < P_MIN_SPEED) { nvx *= P_MIN_SPEED/max(1e-6, spd); nvy *= P_MIN_SPEED/max(1e-6, spd); }
    float npx = px + nvx*P_DT;
    float npy = py + nvy*P_DT;
    if (npx < 0) npx += width; if (npy < 0) npy += height;
    if (npx >= width) npx -= width; if (npy >= height) npy -= height;
    newPos[2*i] = npx; newPos[2*i+1] = npy;
    newVel[2*i] = nvx; newVel[2*i+1] = nvy;
  }

  arrayCopy(newPos, positions);
  arrayCopy(newVel, velocities);
}
