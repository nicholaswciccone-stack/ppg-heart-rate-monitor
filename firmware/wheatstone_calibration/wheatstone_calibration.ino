// Calibration sketch: reads both midpoints of the bridge and estimates the
// photoresistor's resistance with Rcds = R * Vd / (Vs - Vd).
// Based on code shared by Sam in our BME 60A discussion section.
// We used it to pick the bridge resistor values (photoresistor read ~16-19 kOhm with a finger on it).

int Vc_pin = 34;
int Vd_pin = 4;
float Vs = 3.3;

int R = 10000; 
void setup() {
  Serial.begin(115200);
  delay(1000);
  Serial.println("ESP32 Initialized");
}

void loop() {
  float Vc = analogRead(Vc_pin) / 4095.0 * Vs;  

  int rawD = analogRead(Vd_pin);
  float Vd = rawD / 4095.0 * Vs;                
  Serial.print("Vc: ");
  Serial.println(Vc, 4);

  Serial.print("Vd: ");
  Serial.println(Vd, 4);

  Serial.print("Vd raw count: ");
  Serial.println(rawD);

  float Vout = Vc - Vd;                         
  Serial.print("Vout: ");
  Serial.println(Vout, 4);

  float Rcds = R * Vd / (Vs - Vd);              
  Serial.print("Rcds: ");
  Serial.println(Rcds, 2);

  Serial.println();
  delay(250);
}
