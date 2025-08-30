import oscP5.*;
import netP5.*;

class AudioState {
  float amp = 0.0; // overall amplitude 0..1
  float hi = 0.0, mid = 0.0, low = 0.0; // band energies 0..1
  String mode = "synthetic";
  float gain = 1.0;
  void smoothTo(float target, float alpha, String which) {
    if (which == "amp") amp = lerp(amp, target, alpha);
    else if (which == "hi") hi = lerp(hi, target, alpha);
    else if (which == "mid") mid = lerp(mid, target, alpha);
    else if (which == "low") low = lerp(low, target, alpha);
  }
}

class OscBands {
  OscP5 osc;
  int port = 8000;
  AudioState state;
  OscBands(AudioState s, int p) {
    state = s; port = p;
    try { osc = new OscP5(FishCloudSketch.this, port); println("[osc] listening :"+port); }
    catch (Exception e) { println("[osc] init failed:"+e.getMessage()); }
  }
  void handle(OscMessage m) {
    String addr = m.addrPattern();
    if (addr.equals("/audio/hi") && m.typetag().equals("f")) {
      state.hi = constrain(m.get(0).floatValue(), 0, 1) * state.gain;
    } else if (addr.equals("/audio/mid") && m.typetag().equals("f")) {
      state.mid = constrain(m.get(0).floatValue(), 0, 1) * state.gain;
    } else if (addr.equals("/audio/low") && m.typetag().equals("f")) {
      state.low = constrain(m.get(0).floatValue(), 0, 1) * state.gain;
    } else if (addr.equals("/audio/amp") && m.typetag().equals("f")) {
      state.amp = constrain(m.get(0).floatValue(), 0, 1) * state.gain;
    }
  }
}
