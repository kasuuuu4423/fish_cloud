class SceneParams {
  String name;
  float sepRadius=12, aliRadius=40, cohRadius=60;
  float sepWeight=1.2, aliWeight=0.8, cohWeight=0.6;
  float maxSpeed=2.5, maxForce=0.05;
  float centerPull=0.02;
  float driftAmp=0.3;
  float kick=0.0;

  SceneParams(String n) { name=n; }

  void applyAudio(AudioState A) {
    float a = A.amp;
    // Band-mapped behavior: low→cohesion, mid→alignment、hi→separation & kick
    float cohesionBoost = A.low;
    float alignBoost = A.mid;
    float separationBoost = A.hi;

    cohWeight = lerp(0.3, 1.2, cohesionBoost);
    aliWeight = lerp(0.5, 1.2, alignBoost*0.9);
    sepWeight = lerp(1.4, 0.8, a) + separationBoost*0.3;
    maxSpeed  = lerp(1.6, 3.2, a);
    driftAmp  = lerp(0.15, 0.5, 1.0-a);
    kick      = (separationBoost > 0.6) ? (separationBoost-0.6)*0.8 : 0.0;
  }

  PVector spawnPosition(float R) {
    float r = random(30, R*0.7);
    float a = random(TWO_PI); float b = random(-PI/2, PI/2);
    return new PVector(r*cos(a)*cos(b), r*sin(a)*cos(b), r*sin(b));
  }
}

class SceneManager {
  SceneParams[] presets;
  int idx=0;
  SceneManager() {
    presets = new SceneParams[4];
    // 0: Cloud Cohesion
    SceneParams A = new SceneParams("Cloud");
    A.sepRadius=10; A.aliRadius=45; A.cohRadius=80; A.centerPull=0.03; A.driftAmp=0.25;
    presets[0] = A;
    // 1: Isolation Bands
    SceneParams B = new SceneParams("Isolation");
    B.sepRadius=16; B.aliRadius=30; B.cohRadius=35; B.centerPull=0.01; B.driftAmp=0.5;
    presets[1] = B;
    // 2: Birth/Death Pulses
    SceneParams C = new SceneParams("Pulse");
    C.sepRadius=12; C.aliRadius=40; C.cohRadius=60; C.centerPull=0.02; C.driftAmp=0.2;
    presets[2] = C;
    // 3: Orbit Drift
    SceneParams D = new SceneParams("Orbit");
    D.sepRadius=10; D.aliRadius=55; D.cohRadius=90; D.centerPull=0.035; D.driftAmp=0.15;
    presets[3] = D;
  }
  SceneParams current() { return presets[idx]; }
  void set(int i) { idx = constrain(i, 0, presets.length-1); }
}
