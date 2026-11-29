package net.midiandmore.jwebirc;

import java.util.List;

public class SessionReplayTest {

    public static void main(String[] args) {
        stateIsRebuiltWithCurrentNick();
        linesAreBufferedOnlyWhileDetached();
        partAndKickRemoveChannels();
        System.out.println("SessionReplayTest passed");
    }

    private static void stateIsRebuiltWithCurrentNick() {
        SessionReplay replay = new SessionReplay();
        replay.record(":irc.example.com 001 guest :Welcome to the network", null);
        replay.record(":irc.example.com 376 guest :End of MOTD", null);
        replay.record(":guest!id@host JOIN #One", null);
        replay.record(":guest!id@host NICK :renamed", null);
        replay.record(":renamed!id@host JOIN #two", null);

        List<String> lines = replay.stateLines();
        check(lines.equals(List.of(
                ":irc.example.com 001 renamed :Welcome to the network",
                ":irc.example.com 376 guest :End of MOTD",
                ":renamed!id@host JOIN #One",
                ":renamed!id@host JOIN #two")), "state lines: " + lines);
    }

    private static void linesAreBufferedOnlyWhileDetached() {
        SessionReplay replay = new SessionReplay();
        replay.record(":irc.example.com 376 guest :End of MOTD", null);
        replay.record("PING :token", null);
        replay.record(":other!u@h PRIVMSG #one :hello", null);
        check(replay.drainMissed().equals(List.of(":other!u@h PRIVMSG #one :hello")), "missed line");
        check(replay.drainMissed().isEmpty(), "missed lines are drained once");
    }

    private static void partAndKickRemoveChannels() {
        SessionReplay replay = new SessionReplay();
        replay.record(":irc.example.com 001 guest :Welcome", null);
        replay.record(":guest!id@host JOIN #a", null);
        replay.record(":guest!id@host JOIN #b", null);
        replay.record(":guest!id@host PART #a :bye", null);
        replay.record(":op!u@h KICK #b Guest :out", null);
        check(replay.channels().isEmpty(), "channels: " + replay.channels());
    }

    private static void check(boolean condition, String message) {
        if (!condition) {
            throw new AssertionError(message);
        }
    }
}
