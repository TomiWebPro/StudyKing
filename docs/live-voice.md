# Live voice and lessons by call

## Student experience

In a native StudyKing build, select OpenAI with its direct API URL and your own API key in Settings. The project needs GPT-Live-1.2 access. Leave your regular text model selected for planning and chat.

- **Live voice** in Mentor or Tutor opens a spoken conversation about the current chat. Ask for clarification mid-explanation or change languages. Captions show recent tutor speech. This mode does not write the conversation to history.
- **Lesson by call** from lesson details or Tutor uses the same lesson ID, goals and countdown. Start speaking once the mic is on. Try “explain that more slowly” or “quiz me on that.” The tutor uses oral examples and recall prompts. Hang up to return to the lesson. The app adds transcribed student and tutor turns to the lesson history without sending them through grading or tools. Review the transcript for recognition mistakes.
- Calls start with the camera off. Choose **Share camera** and confirm to show your work to OpenAI. Video costs more than audio. Keep people and private details out of frame. Mute affects only the microphone. Choose **Stop camera** to continue by voice. Check small text and skipped steps yourself.
- Choose **Share screen**, review the privacy notice and select **Start sharing**. On desktop choose a window or monitor. On Android approve capture in the system dialog. On iOS capture is limited to the current app. The call panel moves aside to show the page you opened the call from. Close sensitive material and hide notifications first. The microphone remains the only audio source. **Stop sharing** returns to voice. Stop the active source before switching between screen and camera.
- Keep the app in the foreground. The call requests a screen wake lock. Backgrounding, hanging up, losing the connection or reaching the lesson deadline ends audio and video. Muting stops sending speech and leaves the session open. Standby still costs money. See [current model pricing](https://developers.openai.com/api/docs/models/gpt-live-1.2).
- Existing dictation and read-aloud stay separate. If Live is unavailable, the student can choose another input mode. No automatic recording, retry or provider switch occurs.

## Teaching rationale

The useful capability is that students can signal confusion while an explanation is underway. In mentoring, they can correct an assumption before a plan is discussed further. During tutoring, the teacher can yield, ask for a student explanation, then offer a single hint. Short spoken examples also work when students cannot look at slides.

[Project LISTEN’s work on reading tutors](https://www.isca-archive.org/icslp_1998/aist98_icslp.pdf) discusses allowing self-correction before intervening. [Tobin and Capie’s classroom experiment](https://eric.ed.gov/?id=ED196860) examines teacher wait time and questioning. These motivate the prompts to leave thinking time. Neither establishes learning gains for GPT-Live. Evaluate by checking whether students can finish reasoning, interrupt successfully and explain the idea on a later recall question.

## Integration and limits

The LiveVoice interface owns one session. Override liveVoiceFactoryProvider to supply a Gemini or Grok implementation. Translate LiveLesson, speech events, mute and shutdown in that adapter. The UI has no SDP or OpenAI protocol dependency. Only OpenAI is implemented today.

The native client uses a student-supplied key, scoped to the direct OpenAI endpoint. Never embed a shared project key. Browser access is disabled. Managed deployments need a trusted server to broker [WebRTC offers](https://developers.openai.com/api/docs/guides/live). StudyKing sends audio, optional camera or screen video, the topic and up to six recent completed text messages, plus up to four goals for a lesson call. It sets store to false. StudyKing does not save raw audio or video. The [initial offer](https://developers.openai.com/api/reference/resources/live/methods/create/) reserves a send-only video transceiver. Camera or screen sharing attaches a video track to that sender without renegotiating. [Session events](https://developers.openai.com/api/docs/guides/live-conversations) drive readiness, captions, transcript ordering and shutdown. A 30-second idle timeout enables standby. No delegation backend is enabled. Schedule edits, tool use and formal assessments remain in the existing flows.

Platform runners are ignored in this repository. When generating them, follow the [flutter_webrtc setup](https://pub.dev/packages/flutter_webrtc) and configure microphone and network permissions, including Android RECORD_AUDIO, CAMERA and INTERNET, iOS NSMicrophoneUsageDescription and NSCameraUsageDescription, and macOS microphone and camera usage descriptions and entitlements. No phone number, carrier integration or background audio service is required.

Android uses the local studyking_projection plugin to start a [media projection foreground service](https://developer.android.com/develop/background-work/services/fgs/service-types#media-projection) after consent and before WebRTC opens the display. The service supplies its own manifest permissions and localized notification. iOS uses in-app ReplayKit. Allow screen recording in macOS privacy settings before choosing a desktop source.

## Device verification

1. Deny microphone permission. Confirm the call stops and ordinary input remains usable.
2. With a Live-enabled project, start a short call from lesson details. Check both directions on speaker and headphones, interrupt an explanation, switch languages and request a recap without touching the screen.
3. Mute, speak, unmute and resume. Hang up and check that the mic indicator disappears, the lesson contains the spoken turns and no extra graded attempt appears.
4. Repeat with backgrounding, network loss and lesson expiry. Confirm audio and the wake lock stop. Check provider usage after closing.
5. Deny camera permission during a call and verify audio continues. Grant permission and show a handwritten problem. Check that the tutor can discuss it. Mute and unmute, stop and restart video, then background the app and check both capture indicators disappear.
6. Cancel screen capture and check audio continues. Share a window with a sample equation, change it and ask what changed. Verify the selected window is the only one visible. Mute, stop sharing, switch to camera and hang up. Check that the Android notification and capture indicators clear. Repeat with backgrounding and permission denial.
