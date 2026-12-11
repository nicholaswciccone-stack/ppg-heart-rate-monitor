% PPG.m - real-time heart rate monitor for the ESP32 Wheatstone bridge sensor
% Reads the bridge signal streamed by firmware/ppg/ppg.ino, filters it,
% finds heartbeats, checks them with autocorrelation, and saves CSVs.
% Requires MATLAB R2019b+ and the Signal Processing Toolbox.


clear;
clc;
close all;

% Change this to your ESP32's serial port (Windows "COM6", Mac "/dev/cu.usbserial-XXXX")
serialPortName = "COM6";
%% 1. CSV file configuration
rawCsvFile = string(tempname(pwd)) + ".csv";
saveInterval = 1;
pendingRawData = zeros(0,2);
% Variables for session average BPM
sessionBPMSum = 0;
sessionBPMCount = 0;
%% 2. Connect to ESP32
esp32 = serialport(serialPortName,115200);
configureTerminator(esp32,"LF");
esp32.Timeout = 3;
setDTR(esp32,false);
setRTS(esp32,false);
pause(3);
flush(esp32);
%% 3. Circular buffer parameters
fsExpected = 100;
windowDuration = 5;
updateInterval = 0.25;
bufferSize = round(fsExpected*windowDuration);
% Preallocate circular buffers
sensorBuffer = zeros(bufferSize,1);
timeBuffer = zeros(bufferSize,1);
writeIndex = 1;
sampleCount = 0;
firstTime = NaN;
latestTime = 0;
malformedCount = 0;
totalSamples = 0;
%% 4. Butterworth filter parameters
lowCutoff = 0.7;
highCutoff = 3;
%% 5. Reliability variables
BPM = NaN;
isReliable = false;
numPeaks = 0;
fs = NaN;
lastProcessedTime = -Inf;
lastLoggedTime = -Inf;
% Autocorrelation reliability parameters
minCorrelation = 0.30;
maxBPMDifference = 10;
BPMauto = NaN;
correlationStrength = NaN;
%% 6. Initialize figure and graphs
fig = figure( ...
  'Name','Real-Time Heart Rate Monitor', ...
  'NumberTitle','off', ...
  'Color',[1 1 1], ...
  'Position',[100 100 1200 750]);
% Raw Wheatstone bridge signal
ax1 = subplot(3,1,1);
hRaw = plot(nan,nan,'b');
xlabel('Time (s)');
ylabel('ADC Difference (counts)');
title('Raw Wheatstone Bridge Signal');
grid on;
% Filtered signal and detected peaks
ax2 = subplot(3,1,2);
hFiltered = plot(nan,nan,'k');
hold on;
hPeaks = plot(nan,nan,'ro');
hold off;
xlabel('Time (s)');
ylabel('Filtered ADC Difference (counts)');
title('Filtered Signal and Detected Peaks');
legend('Filtered Signal','Detected Peaks');
grid on;
% Heart rate graph
ax3 = subplot(3,1,3);
hBPM = plot(nan,nan,'g-o','LineWidth',1.5);
hold on;
hAverage = yline(0,'--r','Window Average BPM');
hAverage.Visible = 'off';
hold off;
xlabel('Time (s)');
ylabel('Heart Rate (BPM)');
title('Waiting for Heart Rate...');
grid on;
sgtitle('Wheatstone Bridge Optical Heart Rate Monitor');
% Adjust graph widths to make room for BPM display
ax1.Position = [0.09 0.72 0.61 0.19];
ax2.Position = [0.09 0.43 0.61 0.19];
ax3.Position = [0.09 0.14 0.61 0.19];
% Separate autocorrelation figure
figAuto = figure('Name','Autocorrelation', ...
   'NumberTitle','off','Color','w');
axAuto = axes('Parent',figAuto);
hAuto = plot(axAuto,nan,nan,'b','LineWidth',1.5);
xlabel(axAuto,'Time Lag (s)');
ylabel(axAuto,'Normalized Autocorrelation');
title(axAuto,'Autocorrelation of Filtered Signal');
ylim(axAuto,[-1 1]);
grid(axAuto,'on');
%% 7. Current heart rate rectangle
hHRPanel = uipanel(fig, ...
  'Units','normalized', ...
  'Position',[0.75 0.38 0.23 0.27], ...
  'BackgroundColor',[0.90 0.90 0.90], ...
  'BorderType','line');
% Heart rate display heading
hHRTitle = uicontrol(hHRPanel, ...
  'Style','text', ...
  'Units','normalized', ...
  'Position',[0.05 0.76 0.90 0.18], ...
  'String','CURRENT HEART RATE', ...
  'FontSize',13, ...
  'FontWeight','bold', ...
  'BackgroundColor',[0.90 0.90 0.90]);
% Large numerical BPM display
hHRDisplay = uicontrol(hHRPanel, ...
  'Style','text', ...
  'Units','normalized', ...
  'Position',[0.05 0.32 0.90 0.40], ...
  'String','--', ...
  'FontSize',42, ...
  'FontWeight','bold', ...
  'BackgroundColor',[0.90 0.90 0.90]);
% BPM units
hHRUnits = uicontrol(hHRPanel, ...
  'Style','text', ...
  'Units','normalized', ...
  'Position',[0.05 0.19 0.90 0.15], ...
  'String','BPM', ...
  'FontSize',15, ...
  'BackgroundColor',[0.90 0.90 0.90]);
% Signal quality indicator
hHRStatus = uicontrol(hHRPanel, ...
  'Style','text', ...
  'Units','normalized', ...
  'Position',[0.05 0.03 0.90 0.15], ...
  'String','Waiting for signal...', ...
  'FontSize',11, ...
  'FontWeight','bold', ...
  'BackgroundColor',[0.90 0.90 0.90]);
%% 8. Stop and Save button
setappdata(fig,'StopRecording',false);
uicontrol(fig, ...
  'Style','pushbutton', ...
  'String','Stop and Save', ...
  'Units','normalized', ...
  'Position',[0.77 0.80 0.19 0.06], ...
  'BackgroundColor',[0.85 0.30 0.30], ...
  'ForegroundColor',[1 1 1], ...
  'FontSize',12, ...
  'FontWeight','bold', ...
  'Callback',@(src,event) ...
      setappdata(fig,'StopRecording',true));
% Closing figure also requests a stop
fig.CloseRequestFcn = @(src,event) ...
  setappdata(src,'StopRecording',true);
%% 9. Start continuous acquisition
disp('Recording sensor data continuously...');
disp('Click Stop and Save to finish recording.');
startTimer = tic;
lastUpdate = 0;
lastSave = 0;
while isgraphics(fig) && ...
      ~getappdata(fig,'StopRecording')
  % Process button and figure events
  drawnow limitrate;
  if ~isgraphics(fig) || ...
          getappdata(fig,'StopRecording')
      break;
  end
  %% 10. Receive Wheatstone bridge data
  if esp32.NumBytesAvailable > 0
      line = readline(esp32);
      fields = split(strtrim(line),",");
      if numel(fields) == 3 && fields(1) == "DATA"
          timeMs = str2double(fields(2));
          value = str2double(fields(3));
          if isfinite(timeMs) && isfinite(value)
              % Establish initial ESP32 timestamp
              if isnan(firstTime)
                  firstTime = timeMs;
              end
              % Convert milliseconds to seconds
              sampleTime = (timeMs-firstTime)/1000;
              if sampleCount == 0 || ...
                      sampleTime > latestTime
                  %% 11. Store data in circular buffer
                  sensorBuffer(writeIndex) = value;
                  timeBuffer(writeIndex) = sampleTime;
                  latestTime = sampleTime;
                  writeIndex = mod(writeIndex, ...
                      bufferSize) + 1;
                  sampleCount = min(sampleCount+1, ...
                      bufferSize);
                  totalSamples = totalSamples + 1;
                  %% 12. Store raw data for CSV
                  pendingRawData(end+1,:) = ...
                      [sampleTime,value];
              end
          else
              malformedCount = malformedCount + 1;
          end
      else
          malformedCount = malformedCount + 1;
      end
  end
  currentTime = toc(startTimer);
  %% 13. Update every 250 milliseconds
  if currentTime-lastUpdate >= updateInterval
      lastUpdate = currentTime;
      isReliable = false;
      BPM = NaN;
      BPMauto = NaN;
      correlationStrength = NaN;
      % Retrieve circular buffer chronologically
      if sampleCount < bufferSize
          indices = 1:sampleCount;
      else
          indices = [writeIndex:bufferSize, ...
                     1:writeIndex-1];
      end
      sensorCounts = sensorBuffer(indices);
      timeSeconds = timeBuffer(indices);
      % Keep most recent five seconds
      recentIdx = timeSeconds >= ...
          latestTime-windowDuration;
      sensorCounts = sensorCounts(recentIdx);
      timeSeconds = timeSeconds(recentIdx);
      % Update raw signal graph
      set(hRaw,'XData',timeSeconds, ...
          'YData',sensorCounts);
      xLimits = [max(0,latestTime-windowDuration), ...
          max(windowDuration,latestTime)];
      xlim(ax1,xLimits);
      xlim(ax2,xLimits);
      xlim(ax3,xLimits);
      %% Check collected data
      if length(sensorCounts) >= 100 && ...
              latestTime >= windowDuration && ...
              latestTime > lastProcessedTime
          % Calculate actual sampling frequency
          fs = (length(sensorCounts)-1)/ ...
              (timeSeconds(end)-timeSeconds(1));
          if isfinite(fs) && fs > 2*highCutoff
              %% 14. Resample signal
              [tUnique,idx] = unique(timeSeconds);
              t = linspace(tUnique(1),tUnique(end), ...
                  length(sensorCounts))';
              signal = interp1(tUnique, ...
                  sensorCounts(idx),t,'linear');
              %% 15. Butterworth bandpass filter
              [b,a] = butter(2, ...
                  [lowCutoff highCutoff]/(fs/2), ...
                  'bandpass');
              filteredSignal = filtfilt(b,a,signal);
              %% Autocorrelation analysis
              autoSignal = filteredSignal - mean(filteredSignal);
              if std(autoSignal) > 0
                  [acf,lags] = xcorr(autoSignal,'coeff');
                  positiveIdx = lags > 0;
                  acf = acf(positiveIdx);
                  lagSeconds = lags(positiveIdx)/fs;
                  % Update autocorrelation graph
                  if isgraphics(figAuto)
                      set(hAuto,'XData',[0; lagSeconds(:)], ...
                          'YData',[1; acf(:)]);
                  end
                  [autoPeaks,autoLocations] = findpeaks(acf);
                  validIdx = ...
                      lagSeconds(autoLocations) >= 1/highCutoff & ...
                      lagSeconds(autoLocations) <= 1/lowCutoff;
                  autoPeaks = autoPeaks(validIdx);
                  autoLocations = autoLocations(validIdx);
                  if ~isempty(autoPeaks)
                      [correlationStrength,maxIdx] = max(autoPeaks);
                      period = lagSeconds(autoLocations(maxIdx));
                      BPMauto = 60/period;
                  end
              end
              %% 16. Detect heartbeats
              [peaks,locations] = findpeaks( ...
                  filteredSignal, ...
                  'MinPeakDistance',round(0.3*fs), ...
                  'MinPeakProminence', ...
                  0.5*std(filteredSignal));
              numPeaks = length(peaks);
              instantBPM = [];
              bpmTime = [];
              %% 17. Calculate BPM
              if length(locations) >= 2
                  peakTimes = t(locations);
                  peakIntervals = diff(peakTimes);
                  instantBPM = 60./peakIntervals;
                  BPM = 60/mean(peakIntervals);
                  bpmTime = peakTimes(2:end);
                  %% 18. Reliability assessment
                  if isfinite(BPM) && ...
                          BPM >= 40 && ...
                          BPM <= 180 && ...
                          numPeaks >= 3 && ...
                          isfinite(BPMauto) && ...
                          correlationStrength >= minCorrelation && ...
                          abs(BPM-BPMauto) <= maxBPMDifference
                      isReliable = true;
                  end
              end
              lastProcessedTime = latestTime;
              %% 19. Update filtered signal graph
              set(hFiltered, ...
                  'XData',t, ...
                  'YData',filteredSignal);
              set(hPeaks, ...
                  'XData',t(locations), ...
                  'YData',peaks);
              %% 20. Update BPM graph
              set(hBPM, ...
                  'XData',bpmTime, ...
                  'YData',instantBPM);
              if isfinite(BPM)
                  hAverage.Value = BPM;
                  hAverage.Visible = 'on';
                  if isReliable
                      title(ax3,sprintf( ...
                          'Accepted Heart Rate: %.1f BPM',BPM), ...
                          'Color',[0 0.5 0]);
                  else
                      title(ax3,sprintf( ...
                          'Unreliable Heart Rate: %.1f BPM',BPM), ...
                          'Color','r');
                  end
              else
                  hAverage.Visible = 'off';
                  title(ax3,'Not Enough Detected Peaks', ...
                      'Color','r');
              end
          else
              set(hBPM,'XData',[],'YData',[]);
              hAverage.Visible = 'off';
              title(ax3,'Invalid Sampling Frequency', ...
                  'Color','r');
          end
      else
          set(hBPM,'XData',[],'YData',[]);
          hAverage.Visible = 'off';
          title(ax3,'Waiting for New Data...', ...
              'Color','k');
      end
      %% 21. Update current heart rate rectangle
      if isReliable
          % Green: accepted measurement
          displayColor = [0.85 0.95 0.85];
          textColor = [0 0.5 0];
          displayValue = sprintf('%.1f',BPM);
          statusText = 'Accepted Signal';
      elseif latestTime >= windowDuration
          % Red: unreliable measurement
          displayColor = [1 0.85 0.85];
          textColor = [0.8 0 0];
          displayValue = '--';
          statusText = 'Unreliable Signal';
      else
          % Gray: waiting for measurements
          displayColor = [0.90 0.90 0.90];
          textColor = [0.30 0.30 0.30];
          displayValue = '--';
          statusText = 'Waiting for signal...';
      end
      % Update rectangle background
      set(hHRPanel, ...
          'BackgroundColor',displayColor);
      set(hHRTitle, ...
          'BackgroundColor',displayColor, ...
          'ForegroundColor',textColor);
      % Update numerical heart rate
      set(hHRDisplay, ...
          'String',displayValue, ...
          'BackgroundColor',displayColor, ...
          'ForegroundColor',textColor);
      % Update BPM units
      set(hHRUnits, ...
          'BackgroundColor',displayColor, ...
          'ForegroundColor',textColor);
      % Update signal quality status
      set(hHRStatus, ...
          'String',statusText, ...
          'BackgroundColor',displayColor, ...
          'ForegroundColor',textColor);
      drawnow limitrate;
  end
  % Check whether user requested to stop
  if ~isgraphics(fig) || ...
          getappdata(fig,'StopRecording')
      break;
  end
  %% 22. Save raw data every second
  if currentTime-lastSave >= saveInterval
      lastSave = currentTime;
      if ~isempty(pendingRawData)
          save_datastream(pendingRawData,rawCsvFile);
          pendingRawData = zeros(0,2);
      end
      % Display both estimates, including rejected measurements
      fprintf('Peak BPM: %.1f | Autocorrelation BPM: %.1f | Correlation: %.3f\n', ...
          BPM,BPMauto,correlationStrength);
      %% 23. Accumulate accepted BPM measurements
      if isReliable && ...
              lastProcessedTime > lastLoggedTime
          sessionBPMSum = sessionBPMSum + BPM;
          sessionBPMCount = sessionBPMCount + 1;
          lastLoggedTime = lastProcessedTime;
          sessionAverageBPM = ...
              sessionBPMSum/sessionBPMCount;
          fprintf(['Current BPM: %.1f | ' ...
              'Session Average: %.1f\n'], ...
              BPM,sessionAverageBPM);
      else
          disp('No new reliable BPM.');
      end
  end
  pause(0.001);
end
%% 24. Finish recording
disp('Recording stopped. Saving final files...');
% Get date and time when recording stopped
stopTime = datetime('now', ...
  'Format','yyyy-MM-dd_HH-mm-ss-SSS');
fileTimestamp = string(stopTime);
% Close serial connection
clear esp32;
% Close figure
if isgraphics(fig)
  delete(fig);
end
% Save remaining raw measurements
if ~isempty(pendingRawData)
  save_datastream(pendingRawData,rawCsvFile);
end
% Include final accepted BPM if not already accumulated
if isReliable && lastProcessedTime > lastLoggedTime
  sessionBPMSum = sessionBPMSum + BPM;
  sessionBPMCount = sessionBPMCount + 1;
end
%% 25. Create final filenames
finalRawFile = "Raw_Data_" + fileTimestamp + ".csv";
finalBPMFile = "Average_BPM_" + fileTimestamp + ".csv";
% Rename temporary raw data file
if isfile(rawCsvFile)
  [renameSuccess,renameMessage] = ...
      movefile(rawCsvFile,finalRawFile);
  if ~renameSuccess
      warning('Unable to rename raw data file: %s', ...
          renameMessage);
      fprintf('Raw data remains in: %s\n', ...
          rawCsvFile);
  end
end
%% 26. Calculate and save session average BPM
if sessionBPMCount > 0
  sessionAverageBPM = sessionBPMSum/sessionBPMCount;
else
  sessionAverageBPM = NaN;
end
% Create column header
writecell({'Session_Average_BPM'},finalBPMFile);
% Save session average using writematrix
writematrix(sessionAverageBPM,finalBPMFile, ...
  'WriteMode','append');
%% 27. Display final results
fprintf('\nRecording completed.\n');
fprintf('Stop time: %s\n',char(stopTime));
fprintf('Total valid samples: %d\n',totalSamples);
fprintf('Malformed lines ignored: %d\n',malformedCount);
fprintf('Accepted BPM measurements: %d\n', ...
  sessionBPMCount);
fprintf('Session average BPM: %.2f\n', ...
  sessionAverageBPM);
if sessionBPMCount == 0
  disp('No reliable BPM measurements were collected.');
end
if isfile(finalRawFile)
  fprintf('Raw data saved to: %s\n', ...
      fullfile(pwd,finalRawFile));
end
fprintf('Average BPM saved to: %s\n', ...
  fullfile(pwd,finalBPMFile));
disp('Finished saving session.');
%% 28. CSV saving function
function save_datastream(data,filename)
  if ~isfile(filename)
      % Create column headers
      writecell({'Time_s','Raw_ADC_Difference_counts'}, ...
          filename);
  end
  % Append numerical sensor measurements
  writematrix(data,filename, ...
      'WriteMode','append');
end
