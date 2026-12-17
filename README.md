# PulseHUD

A Mac overlay for IB Diploma students. Press **⌥ Space** and a calm, frosted-glass HUD appears over whatever you are doing.

- **Planner:** ManageBac deadlines and Pamoja (Canvas) lessons, ranked by urgency, next to your Apple Reminders.
- **Study Mode:** a focus timer with Pomodoro, Deep Focus, HTML Practice Exam and Light Flashcard Review methods, soft screen dimming, your study playlist, and a catch-up feed during breaks.
- **HTML Practice Exams:** IB-style Paper 1 and Paper 2 questions, answered in a window and graded with a mark-scheme report.
- **Study Vault:** every exam, flashcard deck and note lives in one folder, `~/Library/Application Support/PulseHUD/StudyVault/`, whichever AI wrote it. Cloud (Claude, OpenAI, Gemini) and local (Ollama) work side by side.
- **Quick Capture:** **⌥ ⇧ Space** adds a task or a teacher's comment from any app.

Everything is optional. PulseHUD works with only Apple Reminders, and you can add the rest whenever you like.

## Requirements

macOS with Xcode to build it. Open `PulseHUD.xcodeproj` and run, or:

```sh
xcodebuild -project PulseHUD.xcodeproj -scheme PulseHUD -destination 'platform=macOS' build
```

## Getting your keys and links

Treat these like passwords. PulseHUD keeps tokens and API keys in your Keychain and sends each one only to the service it belongs to. Don't paste them into chats or screenshots.

### Pamoja Canvas access token

1. Sign in at <https://pamojaeducation.instructure.com>.
2. Go to **Account → Settings → Approved Integrations → + New Access Token**.
3. Give it a purpose such as "PulseHUD" and create it. Copy the token straight away, because Canvas only shows it once.
4. Paste it into PulseHUD with the Canvas address `https://pamojaeducation.instructure.com`.

**Tokens expire after 30 days.** PulseHUD shows the days left in Settings and warns you when fewer than 5 remain. PulseHUD only reads from Canvas; it never submits or changes anything.

### ManageBac and Pamoja calendar feeds (`.ics`)

Both services offer a read-only calendar link (an `.ics` feed).

- **ManageBac:** open your calendar page and look for the option to subscribe or export the calendar. Copy the feed link.
- **Pamoja:** do the same from the calendar in your Pamoja (Canvas) account.

Paste each link into PulseHUD's setup. Links starting with `webcal://` work as they are.

The exact wording differs between schools. If you can't find the link, ask your ManageBac coordinator or Pamoja support where the calendar feed is.

### AI keys (all optional)

API keys are billed **separately** from consumer subscriptions. Claude Pro, ChatGPT Plus and Google AI plans don't include API credit, so a key from the sites below needs its own billing or free quota.

| Provider | Where | Steps | Cost |
| --- | --- | --- | --- |
| **Google Gemini** | <https://aistudio.google.com/api-keys> | **Create API key** | Has a free tier with rate limits. The easiest place to start. |
| **Anthropic Claude** | <https://platform.claude.com/keys/api-keys> | **Create key** | Pay-as-you-go API billing, separate from Claude Pro. Add credit first. |
| **OpenAI** | <https://platform.openai.com/api-keys> | **Create new secret key** | Pay-as-you-go API billing, separate from ChatGPT Plus. Add credit first. |

Copy the key when it is shown, because most sites won't show it again. Paste it into PulseHUD under **AI Study Assistant** (during setup) or **Settings → AI Assistant & Study Vault**.

### Free, offline option: Ollama

No account, key or subscription. It runs on your Mac.

```sh
brew install ollama
```

or download it from <https://ollama.com>. In PulseHUD, press **Install & Setup Local Ollama**. It starts Ollama and downloads a model sized for your Mac's memory, with a progress bar. Local models are slower and less accurate than cloud ones, so check graded exams with a teacher.

## Starting onboarding again

The welcome only appears on first launch. To see it again, use either of these:

- In PulseHUD: **Settings → Re-run First-Time Setup**.
- In Terminal, quit PulseHUD, then reset the flag:

  ```sh
  defaults delete <bundle-id> hasCompletedFirstLaunchSetup
  ```

  Find your bundle ID with `osascript -e 'id of app "PulseHUD"'`, or in Xcode under the target's **Signing & Capabilities**.

Resetting onboarding doesn't delete your feeds, keys or Study Vault.
