// Note that the bread board are wired in a Wheatstone bridge

int photoPin = 4; //set photoresistor to GPIO pin 4
int rPin = 34; //set other resistor pin to GPIO pin 34
unsigned long lastSample = 0;  //Unsigned long stores large data, last sample makes a baseline for each reading

void setup() {
  Serial.begin(115200);
}

void loop() {
  unsigned long now = millis();  // records amount of ms when the esp32 starts 

  if (now - lastSample >= 10) {       // checks to see 10ms has past or samples at 100 samples per second
    lastSample = now;    // reset clock and saves time 
    int photoRaw = analogRead(photoPin);  //reads voltage on photoresistor side as raw #
    int rRaw = analogRead(rPin);  //reads voltage on resistor side 
    int raw = photoRaw - rRaw;  //subtracts both sides to get the bridge output 
    Serial.printf("DATA,%lu,%d\n", now, raw); // prints both time and voltage 
  }
}

