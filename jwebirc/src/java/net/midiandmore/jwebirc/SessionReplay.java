package net.midiandmore.jwebirc;

import jakarta.websocket.Session;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * Keeps the state of a persistent IRC session so a browser that (re)attaches
 * later can be brought up to date: the registration burst, the joined channels
 * and everything received while no browser was connected.
 */
final class SessionReplay {

    static final int MAX_REGISTRATION_LINES = 500;
    static final int MAX_MISSED_LINES = 2000;
    private static final String DEFAULT_MASK = "jwebirc@jwebirc";

    /**
     * A parsed IRC line without message tags. {@code params} includes the trailing parameter.
     */
    record Parsed(String tags, String source, String command, List<String> params) {

        String nick() {
            if (source.isEmpty()) {
                return "";
            }
            int bang = source.indexOf('!');
            return bang >= 0 ? source.substring(0, bang) : source;
        }

        String mask() {
            int bang = source.indexOf('!');
            return bang >= 0 ? source.substring(bang + 1) : "";
        }

        String param(int index) {
            return index < params.size() ? params.get(index) : "";
        }
    }

    private final List<String> registration = new ArrayList<>();
    private final Set<String> channels = new LinkedHashSet<>();
    private final Deque<String> missed = new ArrayDeque<>();
    private boolean registrationDone;
    private String nick = "";
    private String mask = DEFAULT_MASK;
    private Session client;

    static Parsed parse(String line) {
        String rest = line == null ? "" : line.strip();
        String tags = "";
        if (rest.startsWith("@")) {
            int space = rest.indexOf(' ');
            if (space < 0) {
                return new Parsed(rest, "", "", List.of());
            }
            tags = rest.substring(0, space);
            rest = rest.substring(space + 1).stripLeading();
        }
        String source = "";
        if (rest.startsWith(":")) {
            int space = rest.indexOf(' ');
            if (space < 0) {
                return new Parsed(tags, rest.substring(1), "", List.of());
            }
            source = rest.substring(1, space);
            rest = rest.substring(space + 1).stripLeading();
        }
        String trailing = null;
        int trailingStart = rest.indexOf(" :");
        if (trailingStart >= 0) {
            trailing = rest.substring(trailingStart + 2);
            rest = rest.substring(0, trailingStart);
        }
        List<String> tokens = new ArrayList<>();
        for (String token : rest.split(" +")) {
            if (!token.isEmpty()) {
                tokens.add(token);
            }
        }
        if (tokens.isEmpty()) {
            return new Parsed(tags, source, "", List.of());
        }
        String command = tokens.remove(0).toUpperCase(Locale.ROOT);
        if (trailing != null) {
            tokens.add(trailing);
        }
        return new Parsed(tags, source, command, tokens);
    }

    /**
     * Records a line received from the IRC server and updates the tracked state.
     *
     * @param line the raw line from the IRC server
     * @param fallback the session used by the IRC reader thread
     * @return the browser session that must receive the line; it may be closed or null
     */
    synchronized Session record(String line, Session fallback) {
        Session target = client != null ? client : fallback;
        boolean attached = target != null && target.isOpen();
        Parsed parsed = parse(line);
        String command = parsed.command();
        if (command.isEmpty() || "PING".equals(command) || "PONG".equals(command)) {
            return target;
        }
        trackState(parsed);
        if (!registrationDone) {
            // Nick rejections and nick changes during registration must not re-trigger client nick handling.
            boolean replayable = !"NICK".equals(command) && !"432".equals(command)
                    && !"433".equals(command) && !"436".equals(command) && !"437".equals(command);
            if (replayable && registration.size() < MAX_REGISTRATION_LINES) {
                registration.add(line);
            }
            if ("376".equals(command) || "422".equals(command)) {
                registrationDone = true;
            }
        } else if (!attached) {
            if (missed.size() >= MAX_MISSED_LINES) {
                missed.removeFirst();
            }
            missed.addLast(line);
        }
        return target;
    }

    private void trackState(Parsed parsed) {
        switch (parsed.command()) {
            case "001" -> nick = parsed.param(0);
            case "NICK" -> {
                if (isSelf(parsed.nick())) {
                    nick = parsed.param(0);
                }
            }
            case "JOIN" -> {
                if (isSelf(parsed.nick())) {
                    if (!parsed.mask().isEmpty()) {
                        mask = parsed.mask();
                    }
                    for (String channel : parsed.param(0).split(",")) {
                        if (!channel.isEmpty()) {
                            channels.add(channel);
                        }
                    }
                }
            }
            case "PART" -> {
                if (isSelf(parsed.nick())) {
                    removeChannels(parsed.param(0));
                }
            }
            case "KICK" -> {
                if (isSelf(parsed.param(1))) {
                    removeChannels(parsed.param(0));
                }
            }
            default -> {
            }
        }
    }

    private boolean isSelf(String other) {
        return !nick.isEmpty() && nick.equalsIgnoreCase(other);
    }

    private void removeChannels(String list) {
        for (String channel : list.split(",")) {
            channels.removeIf(existing -> existing.equalsIgnoreCase(channel));
        }
    }

    /**
     * Lines that rebuild the client state: registration burst and own channel joins.
     * The welcome line is rewritten to the current nick so the client stays in sync.
     */
    synchronized List<String> stateLines() {
        List<String> lines = new ArrayList<>();
        for (String line : registration) {
            Parsed parsed = parse(line);
            if ("001".equals(parsed.command()) && !nick.isEmpty()) {
                lines.add(rewriteWelcome(line, parsed));
            } else {
                lines.add(line);
            }
        }
        for (String channel : channels) {
            lines.add(":" + nick + "!" + mask + " JOIN " + channel);
        }
        return lines;
    }

    private String rewriteWelcome(String line, Parsed parsed) {
        String tags = parsed.tags().isEmpty() ? "" : parsed.tags() + " ";
        List<String> params = new ArrayList<>(parsed.params());
        params.set(0, nick);
        int last = params.size() - 1;
        StringBuilder builder = new StringBuilder(tags).append(':').append(parsed.source()).append(" 001");
        for (int i = 0; i < params.size(); i++) {
            builder.append(' ');
            if (i == last && i > 0) {
                builder.append(':');
            }
            builder.append(params.get(i));
        }
        return builder.toString();
    }

    synchronized List<String> channels() {
        return new ArrayList<>(channels);
    }

    synchronized List<String> drainMissed() {
        List<String> lines = new ArrayList<>(missed);
        missed.clear();
        return lines;
    }

    synchronized void attach(Session session) {
        client = session;
    }

    synchronized String nick() {
        return nick;
    }
}
