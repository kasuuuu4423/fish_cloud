class Swarm {
  ArrayList<Boid> boids = new ArrayList<Boid>();
  float worldR = 400;
  int targetN = 5000;
  int rngSeed;
  int classes = 3;
  int[] classColors;
  float[][] classWeights; // [class][sep,ali,coh,speed]
  boolean rotateCam = false; // screen-edge boundary prefers no rotation
  PShape[] clouds;
  int[] lastCountPerClass;
  int neighborStride = 24; // lower CPU load

  Swarm(int n, int seed) {
    rngSeed = seed;
    targetN = n;
    reset();
  }

  void reset() {
    boids.clear();
    randomSeed(rngSeed);
    noiseSeed(rngSeed);
    setupClasses();
    clouds = new PShape[classes];
    lastCountPerClass = new int[classes];
    for (int i = 0; i < targetN; i++) {
      float r = random(50, worldR * 0.8);
      float a = random(TWO_PI);
      float b = random(-PI/2, PI/2);
      PVector p = new PVector(r*cos(a)*cos(b), r*sin(a)*cos(b), r*sin(b));
      int sp = int(random(classes));
      int c = classColors[sp];
      boids.add(new Boid(p.x, p.y, p.z, i*0.13, sp, c));
    }
    rebuildShapesIfNeeded();
  }

  int count() { return boids.size(); }

  void update(SceneParams P) {
    // birth/death to maintain population
    if (boids.size() < targetN) {
      int add = min(50, targetN - boids.size());
      for (int i = 0; i < add; i++) {
        PVector p = P.spawnPosition(worldR);
        int sp = int(random(classes));
        int c = classColors[sp];
        boids.add(new Boid(p.x, p.y, p.z, frameCount + i, sp, c));
      }
    } else if (boids.size() > targetN) {
      for (int i = 0; i < 10 && boids.size() > targetN; i++) boids.remove(boids.size()-1);
    }

    // Boids rules (limited neighborhood for speed)
    int n = boids.size();
    for (int i = 0; i < n; i++) {
      Boid b = boids.get(i);
      PVector sep = new PVector();
      PVector ali = new PVector();
      PVector coh = new PVector();
      int cntAli=0, cntCoh=0;

      for (int j = i+1; j < n; j+=neighborStride) { // stronger sampling reduction
        Boid o = boids.get(j);
        float d = dist(b.pos.x, b.pos.y, b.pos.z, o.pos.x, o.pos.y, o.pos.z);
        if (d < P.sepRadius && d > 0) {
          PVector diff = PVector.sub(b.pos, o.pos);
          diff.normalize().div(d);
          sep.add(diff);
        }
        if (d < P.aliRadius) { ali.add(o.vel); cntAli++; }
        if (d < P.cohRadius) { coh.add(o.pos); cntCoh++; }
      }
      float[] w = classWeights[b.species];
      float sepW = P.sepWeight * w[0];
      float aliW = P.aliWeight * w[1];
      float cohW = P.cohWeight * w[2];
      float spdW = w[3];
      if (cntAli>0) { ali.div(cntAli); ali.setMag(b.maxSpeed).sub(b.vel).limit(P.maxForce).mult(aliW); }
      if (cntCoh>0) { coh.div(cntCoh); coh.sub(b.pos).setMag(b.maxSpeed).sub(b.vel).limit(P.maxForce).mult(cohW); }
      if (sep.mag() > 0) { sep.setMag(b.maxSpeed).sub(b.vel).limit(P.maxForce).mult(sepW); }

      // Centering force and noise drift
      PVector center = PVector.mult(b.pos, -1).limit(P.centerPull);
      float t = frameCount * 0.005;
      PVector drift = new PVector(
        (noise(b.pos.x*0.003, t) - 0.5),
        (noise(b.pos.y*0.003, t+10) - 0.5),
        (noise(b.pos.z*0.003, t+20) - 0.5)
      ).mult(P.driftAmp);

      // Soft boundary: slow down and nudge inward near world edge
      PVector boundary = softRectBoundary(b.pos, b.vel, width*0.5, height*0.5, worldR, 80, 0.08, 0.12);

      b.applyForce(sep);
      b.applyForce(ali);
      b.applyForce(coh);
      b.applyForce(center);
      b.applyForce(drift);
      b.applyForce(boundary);

      // Audio kick → brief acceleration
      if (P.kick > 0.01) b.applyForce(b.vel.copy().setMag(P.kick));

      b.maxForce = P.maxForce;
      b.maxSpeed = P.maxSpeed * spdW;
      b.update();
      // Wrap only in Z to keep a 2.5D aquarium; X/Y bounded by screen edges
      if (b.pos.z > worldR) b.pos.z = -worldR; else if (b.pos.z < -worldR) b.pos.z = worldR;
    }
    // Sync PShape vertices to current positions
    rebuildShapesIfNeeded();
    int[] curs = new int[classes];
    for (int i = 0; i < n; i++) {
      Boid b = boids.get(i);
      int ci = b.species;
      int idx = curs[ci]++;
      if (clouds[ci] != null && idx < clouds[ci].getVertexCount()) {
        clouds[ci].setVertex(idx, b.pos.x, b.pos.y, b.pos.z);
      }
    }
  }

  void draw() {
    // Immediate drawing for reliability
    strokeWeight(3);
    beginShape(POINTS);
    int n = boids.size();
    for (int i = 0; i < n; i++) {
      Boid b = boids.get(i);
      stroke(b.col);
      vertex(b.pos.x, b.pos.y, b.pos.z);
    }
    endShape();
  }

  void setupClasses() {
    classes = 3; // L/M/H responsiveness archetypes
    classColors = new int[]{ color(180,200,255,200), color(200,255,200,200), color(255,200,220,200) };
    classWeights = new float[classes][4];
    // sep, ali, coh, speed multipliers
    classWeights[0] = new float[]{ 1.0, 0.9, 1.2, 0.9 }; // low-react: cohesion寄り
    classWeights[1] = new float[]{ 1.0, 1.1, 1.0, 1.0 }; // mid-react: alignment寄り
    classWeights[2] = new float[]{ 1.2, 0.9, 0.9, 1.1 }; // high-react: separation寄り、速い
  }

  void rebuildShapesIfNeeded() {
    int[] cnt = new int[classes];
    for (int i = 0; i < boids.size(); i++) cnt[boids.get(i).species]++;
    for (int c = 0; c < classes; c++) {
      if (clouds == null || clouds[c] == null || lastCountPerClass[c] != cnt[c]) {
        clouds[c] = createShape();
        clouds[c].beginShape(POINTS);
        clouds[c].noFill();
        clouds[c].stroke(classColors[c]);
        clouds[c].strokeWeight(3);
        for (int i = 0; i < cnt[c]; i++) clouds[c].vertex(0,0,0);
        clouds[c].endShape();
        lastCountPerClass[c] = cnt[c];
      }
    }
  }

  PVector softRectBoundary(PVector p, PVector v, float halfW, float halfH, float halfZ, float margin, float kIn, float kFric) {
    PVector f = new PVector();
    float overX = abs(p.x) - (halfW - margin);
    if (overX > 0) f.x += -sign(p.x) * kIn * (overX / margin);
    float overY = abs(p.y) - (halfH - margin);
    if (overY > 0) f.y += -sign(p.y) * kIn * (overY / margin);
    float overZ = abs(p.z) - (halfZ - margin);
    if (overZ > 0) f.z += -sign(p.z) * 0.5 * kIn * (overZ / margin);
    // Edge friction to slow down near borders
    float proxX = constrain((abs(p.x) - (halfW - margin*1.2)) / (margin*0.8), 0, 1);
    float proxY = constrain((abs(p.y) - (halfH - margin*1.2)) / (margin*0.8), 0, 1);
    f.x += -v.x * kFric * proxX;
    f.y += -v.y * kFric * proxY;
    return f;
  }

  float sign(float x) { return x < 0 ? -1 : 1; }
}
