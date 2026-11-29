package net.midiandmore.jwebirc;

public class PersistentAccountsTest {
    private static final String SALT = "AAAAAAAAAAAAAAAAAAAAAA==";
    private static final String A = "TasoevHAVElvtm/FL/X0gGakqfejIZ485IYMC65bXcM=";
    private static final String B = "sCS/whYwtVstG4VqhGN+c4SGtTko1I1Bq/7xqptNXbw=";

    public static void main(String[] args) {
        PersistentAccounts accounts = new PersistentAccounts("alice:" + SALT + ":" + A
                + ";bob:" + SALT + ":" + B);
        check(accounts.authenticate("alice", "test password A"), "Alice's credentials");
        check(accounts.authenticate("bob", "test password B"), "Bob's credentials");
        check(!accounts.authenticate("alice", "test password B"), "Accounts do not share passwords");
        check(!accounts.authenticate("unknown", "test password A"), "Unknown account");
        check(!accounts.authenticate("alice", ""), "Blank password");
        check(accounts.authenticate("alice", "test password A"), "Success clears failure count");
        for (int i = 0; i < 5; i++) {
            check(!accounts.authenticate("alice", "incorrect"), "Incorrect password");
        }
        check(!accounts.authenticate("alice", "test password A"), "Locked account");
        check(accounts.authenticate("bob", "test password B"), "Lockout is per account");
        check(new PersistentAccounts("").isEmpty(), "Empty configuration");
        invalid("alice:" + SALT + ":" + A + ";broken");
        invalid("alice:" + SALT + ":" + A + ";alice:" + SALT + ":" + B);
        invalid("alice:bad:bad");
        check(PersistentAccounts.sameOrigin("https://chat.example", "https", "chat.example", 443), "Same origin");
        check(PersistentAccounts.sameOrigin("https://chat.example:8443", "https", "chat.example", 8443), "Custom port");
        check(!PersistentAccounts.sameOrigin("https://evil.example", "https", "chat.example", 443), "Cross origin");
        check(!PersistentAccounts.sameOrigin(null, "https", "chat.example", 443), "Missing origin");
        check(!PersistentAccounts.sameOrigin("http://chat.example", "https", "chat.example", 443), "Wrong scheme");
        System.out.println("PersistentAccountsTest passed");
    }

    private static void invalid(String configuration) {
        try {
            new PersistentAccounts(configuration);
            throw new AssertionError("Invalid configuration accepted");
        } catch (IllegalArgumentException expected) {
            // Expected.
        }
    }

    private static void check(boolean value, String message) {
        if (!value) {
            throw new AssertionError(message);
        }
    }
}
