# Wearable PPG Heart Rate Monitor

A finger-clip heart rate monitor built from a red LED, a photoresistor, and an ESP32, with a MATLAB script that filters the signal and shows BPM live.

**Status:** finished class project (BME 60A, Dec 2026). It works, but it needs the hardware to run.

![Live MATLAB display: raw bridge signal, filtered signal with detected peaks, and heart rate](images/live-monitor.png)

![Demo: finger in the clip, BPM updating live in MATLAB](images/demo.gif)

## Why we built it

This was Project 3 for BME 60A at UC Irvine. Our group of five had to build a pulse sensor from basic parts (an LED, a photoresistor, a few resistors, and an ESP32) and get a believable heart rate out of it. It uses photoplethysmography (PPG), the same idea behind pulse oximeters and smartwatches.

## How it works

1. **Sensor.** A red LED shines through your fingertip onto a CdS photoresistor. Every heartbeat pushes a little more blood into the finger. That blocks a little more light, and the photoresistor's resistance changes.
2. **Circuit.** The photoresistor sits in one arm of a Wheatstone bridge. The bridge subtracts out the big constant light level, so the small pulse changes are easier to see.

   ![Circuit schematic: 10 kΩ divider (VC to GPIO 34), 10 kΩ and photoresistor (VD to GPIO 4), and the red LED with a 220 Ω resistor](images/circuit-schematic.png)

3. **ESP32 firmware** (`firmware/ppg/ppg.ino`). It reads both sides of the bridge every 10 ms (100 Hz) and sends `DATA,<ms>,<difference>` over serial.
4. **MATLAB** (`matlab/PPG.m`):
   - keeps the last 5 seconds in a circular buffer (500 samples)
   - band-pass filters it with a 2nd-order Butterworth filter at 0.7 to 3 Hz (about 42 to 180 BPM), using `filtfilt` so the peaks don't shift in time
   - finds peaks with `findpeaks` and turns the gaps between peaks into BPM
   - gets a second BPM estimate from the autocorrelation of the same window
   - only **accepts** a reading if it's 40 to 180 BPM, has at least 3 peaks, has autocorrelation of 0.30 or higher, and the two estimates agree within 10 BPM
   - saves the raw data and the session's average BPM to timestamped CSV files when you hit **Stop and Save**

| Breadboard circuit | Final housing |
|---|---|
| ![ESP32 and Wheatstone bridge on a breadboard](images/breadboard-circuit.jpg) | ![3D-printed PETG finger housing with the LED inside](images/housing-final.jpg) |

## Results

We wore the monitor and a Garmin Vivoactive 6 at the same time. We waited until each person's waveform was steady, then compared the two readings. Across five people, the **average error was 2.79%**. The best reading was 1.2% off (75.9 vs 75 BPM), and the worst was 4.6% off.

![Autocorrelation of the filtered signal](images/autocorrelation.png)

The autocorrelation plot shows how regular the signal is. The first big peak after zero is one heartbeat period. That's the second BPM estimate we check the peak count against.

## What didn't work

- **Bridge not balanced.** The photoresistor read about 16 to 19 kΩ with a finger on it, so the other arms should have been around 18 kΩ. We only had 10 kΩ resistors, so the bridge sat at about -0.85 V instead of 0. The filter removes that offset, but a balanced bridge would give a cleaner signal.
- **GPIO 2 broke uploads.** GPIO 2 on the ESP32 is a strapping pin, and the bridge voltage on it stopped the board from uploading. Moving that input to GPIO 34 fixed it.
- **Wrong code on the board.** While we were filming the demo, the signal suddenly looked terrible. It turned out the ESP32 had been flashed with code for a different circuit on the same pins.
- **Housing print problems.** The spring rod didn't print, the finger hole was too small, and the wiring hole didn't come out. We drilled holes, melted openings with a hot metal chopstick, and held it shut with a hair tie. It worked, but any finger movement still shows up as noise.
- **Small test.** It was only tested on five people at rest, against a consumer watch rather than a medical device. So 2.79% is a good sign, but it isn't a validation.

## What I'd do next

- Use resistors close to 18 kΩ so the bridge actually balances.
- Design the housing myself in SolidWorks, sized for real fingers, with slots for the LED and photoresistor and a channel for the wires.
- Add a hinge and soft padding so the pressure on the finger stays the same.
- Test on more people, while moving, and against a pulse oximeter instead of a watch.

## Repo layout

```
firmware/ppg/ppg.ino                                    streams the bridge output at 100 Hz
firmware/wheatstone_calibration/wheatstone_calibration.ino   measures the photoresistor to pick resistor values
matlab/PPG.m                                            live filtering, BPM, CSV saving
images/                                                 screenshots, photos, schematic, demo GIF
```

## How to run it

**Hardware:** ESP32 dev board, red LED, CdS photoresistor, three 10 kΩ resistors (18 kΩ would be better), breadboard and jumpers. Wire the photoresistor side of the bridge to GPIO 4 and the reference side to GPIO 34.

**Software:**
- Arduino IDE with the ESP32 board package installed
- MATLAB R2019b or newer (for `serialport`) with the Signal Processing Toolbox

**Steps:**
1. (Optional) Upload `firmware/wheatstone_calibration/wheatstone_calibration.ino` first and open the Serial Monitor at 115200 baud. Put your finger over the sensor and note the `Rcds` value. The fixed resistors in the bridge should be close to that.
2. Open `firmware/ppg/ppg.ino` in the Arduino IDE and upload it to the ESP32.
3. Close the Arduino Serial Monitor. Only one program can use the port at a time.
4. Open `matlab/PPG.m` and set `serialPortName` at the top to your board's port. On Windows it looks like `"COM6"`. On a Mac it looks like `"/dev/cu.usbserial-0001"`.
5. Run the script, put your finger in the clip, and hold still. It needs about 5 seconds of data before it shows a BPM.
6. Click **Stop and Save**. `Raw_Data_<time>.csv` and `Average_BPM_<time>.csv` are saved in the current folder.

## What I learned

- Hardware choices matter more than filtering. A loose finger or the wrong resistor creates noise you can't fully filter out afterward.
- Read the pinout before wiring. Strapping pins on the ESP32 can stop it from booting or uploading.
- A single BPM number can lie. Checking it against a second method (autocorrelation) and rejecting readings when they disagree made the display a lot more trustworthy.
- Real-time code is mostly bookkeeping: buffers, timestamps, bad serial lines, and making sure the data still saves when you close the window.

## Credits

Group 23, BME 60A, UC Irvine (Fall 2026): Nick Ciccone, Margarita Maria Hernandez Huaracha, Rahmah Jaffar, Sofia Gabriela Fajardo Delgado, Sophie Tsulaia.

**My part:** I built the circuit and the Wheatstone bridge, wrote the ESP32 firmware in the Arduino IDE, and calibrated the sensor against the MATLAB code.

Sam from our discussion section explained Butterworth filtering to us and shared the resistance-measuring code that the calibration sketch is based on. The housing was adapted from a [pulse oximeter SolidWorks design on Portfolium](https://portfolium.org/entry/pulse-oximeter-solidworks-cad-design) by R. Ganesh (2023).
