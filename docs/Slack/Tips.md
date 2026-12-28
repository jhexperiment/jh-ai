# Slack tips

Hermes replies in a Slack thread. After the first mention, later replies in that thread do not need another `@mention`.

Slash commands work in a DM or in the channel composer. Slack blocks slash commands inside threads, so use the `!` prefix there: `!help`, `!new`, `!stop`.

## Start a new session and keep the old history

`/new` starts a fresh Hermes session with empty context. The previous transcript stays in Hermes history and in Slack. You can reopen it later with `/resume`.

In a DM, or in the channel outside a thread:

```text
/title routing-debug
/new
```

Inside a thread:

```text
!title routing-debug
!new
```

A new `@hermes2` mention in the channel also starts a new thread. On this Slack setup that thread gets its own session, and the earlier thread stays intact.

To list recent sessions for this chat:

```text
/resume
```

or, in a thread:

```text
!resume
```

Resume one by number, name, or id:

```text
!resume routing-debug
```

`/resume` switches you back into the old session. It does not copy that history into the new session.

## Pull context from an old session into a new one

`/new` starts empty on purpose. To carry the old conversation forward, branch it or ask the new session to look the old one up.

### Copy the whole current session

From the old thread:

```text
!branch slack-streaming
```

On Slack this opens a sibling thread with a copy of the current history. The original thread stays on the old session. Use `!branch --here slack-streaming` to switch the current chat onto the copy.

### Recall part of an old session

After `!new`, tell Hermes what to recall:

```text
Look up the previous Slack session about enabling streaming and summarize the decisions and remaining issues.
```

Hermes can search stored sessions with `session_search`. If you know the session id, point at it directly:

```text
Read @session:default/20261227_093143_ebcd8f52 and continue from the last confirmed settings.
```
