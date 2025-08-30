// Copied from FishCloudSketch version
class Boid {
  PVector pos, vel, acc;
  float maxSpeed, maxForce;
  boolean alive = true;
  int age = 0;
  int species = 0; // class id
  int col = 0xffffffff;

  Boid(float x, float y, float z, float seed, int sp, int colArg) {
    pos = new PVector(x, y, z);
    float a = noise(seed) * TWO_PI;
    vel = new PVector(cos(a), sin(a), sin(a*0.7));
    acc = new PVector();
    maxSpeed = 2.5;
    maxForce = 0.05;
    species = sp;
    col = colArg;
  }

  void applyForce(PVector f) { acc.add(f); }

  void update() {
    vel.add(acc);
    vel.limit(maxSpeed);
    pos.add(vel);
    acc.mult(0);
    age++;
  }

  void wrap(float r) {
    if (pos.x > r) pos.x = -r; if (pos.x < -r) pos.x = r;
    if (pos.y > r) pos.y = -r; if (pos.y < -r) pos.y = r;
    if (pos.z > r) pos.z = -r; if (pos.z < -r) pos.z = r;
  }
}
