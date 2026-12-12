package net.midiandmore.jwebirc;

import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Builds the raw IRC line for an optional, freely configurable services login
 * (for example {@code /msg NickServ IDENTIFY %ACCOUNT% %PASSWORD%}).
 * It replaces SASL when enabled.
 */
final class ServiceLogin {

    static final String DEFAULT_COMMAND = "/msg NickServ IDENTIFY %ACCOUNT% %PASSWORD%";

    private static final Pattern PLACEHOLDER = Pattern.compile("%(ACCOUNT|PASSWORD|NICK)%");

    private ServiceLogin() {
    }

    /**
     * Expands the placeholders {@code %ACCOUNT%}, {@code %PASSWORD%} and
     * {@code %NICK%} and converts the command into a raw IRC line.
     * {@code /msg}, {@code /privmsg} and {@code /query} become PRIVMSG,
     * {@code /notice} becomes NOTICE, {@code /quote} and {@code /raw} send the
     * remainder unchanged and any other command is sent as a raw IRC line.
     *
     * @return the IRC line or {@code null} if the command is unusable
     */
    static String build(String template, String account, String password, String nick) {
        String command = template == null || template.isBlank() ? DEFAULT_COMMAND : template.trim();
        String effectiveAccount = account == null || account.isBlank() ? nick : account;
        Matcher matcher = PLACEHOLDER.matcher(command);
        StringBuilder expanded = new StringBuilder();
        while (matcher.find()) {
            String value = switch (matcher.group(1)) {
                case "ACCOUNT" -> effectiveAccount;
                case "PASSWORD" -> password;
                default -> nick;
            };
            matcher.appendReplacement(expanded, Matcher.quoteReplacement(clean(value)));
        }
        matcher.appendTail(expanded);
        command = expanded.toString();
        if (command.startsWith("/")) {
            command = command.substring(1);
        }
        int space = command.indexOf(' ');
        String verb = (space < 0 ? command : command.substring(0, space)).toLowerCase(Locale.ROOT);
        String rest = space < 0 ? "" : command.substring(space + 1).trim();
        switch (verb) {
            case "msg", "privmsg", "query":
                return message("PRIVMSG", rest);
            case "notice":
                return message("NOTICE", rest);
            case "quote", "raw":
                return rest.isEmpty() ? null : rest;
            default:
                return command.isBlank() ? null : command;
        }
    }

    private static String message(String ircCommand, String rest) {
        int space = rest.indexOf(' ');
        if (space <= 0 || rest.substring(space + 1).isBlank()) {
            return null;
        }
        return ircCommand + " " + rest.substring(0, space) + " :" + rest.substring(space + 1).trim();
    }

    private static String clean(String value) {
        return value == null ? "" : value.replaceAll("[\\r\\n\\u0000]", "");
    }
}
