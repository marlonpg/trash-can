package com.towergame.server.admin;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.game.Character;
import com.towergame.server.game.Items;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.store.CharacterStore.Ban;
import com.towergame.server.store.CharacterStore.Player;
import com.towergame.server.store.PasswordHasher;
import com.towergame.server.util.Log;
import com.towergame.server.world.World;

import java.util.Map;
import java.util.Random;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.function.Function;

/**
 * The Tower Studio's Players tab (support): find a player, see their character (gear, bag, vault, jewels,
 * the corpse they left), and fix what went wrong: give back a lost item, gold or jewels, take away a
 * duplicated item, hand them their corpse, kick, ban, set a new password.
 *
 * Server authority stays: every change is an action the server makes on the character (on the live hero
 * if they're online, so their game shows it at once; else in the database), never a save sent from outside.
 * Every change needs a reason and goes to the support log (who, when, what, why; removed items in full, so
 * they can be given back).
 */
final class PlayerTools {
    static final int LIST_LIMIT = 100, LOG_LIMIT = 200;
    private static final long WAIT_S = 10;

    private final World world;
    private final CharacterStore store;
    private final Random rng = new Random();

    PlayerTools(World world, CharacterStore store) {
        this.world = world;
        this.store = store;
    }

    // ------------------------------------------------------------------ reading

    JsonObject list(String query) throws CharacterStore.StoreException {
        Map<Long, JsonObject> online = online();
        JsonArray a = new JsonArray();
        for (Player p : store.findPlayers(query == null ? "" : query.trim(), LIST_LIMIT)) a.add(row(p, online.get(p.accountId())));
        JsonObject o = new JsonObject();
        o.add("players", a);
        o.addProperty("online", online.size());
        return o;
    }

    /** One player: the account, the character (live if online), and their support log. */
    JsonObject get(long id) throws CharacterStore.StoreException {
        Player p = player(id);
        JsonObject live = online().get(id);
        JsonObject o = new JsonObject();
        o.add("player", row(p, live));
        JsonObject save = live != null ? await(world.ask(() -> world.saveOf(id))) : null;
        if (save == null) {
            String json = store.loadCharacter(id);
            if (json != null) save = Character.fromJson(JsonParser.parseString(json).getAsJsonObject()).toJson();
        }
        if (save != null) o.add("save", save);
        o.add("log", log(id).getAsJsonArray("log"));
        return o;
    }

    JsonObject log(long id) throws CharacterStore.StoreException {
        JsonArray a = new JsonArray();
        for (CharacterStore.Audit e : store.auditLog(id, LOG_LIMIT)) {
            JsonObject l = new JsonObject();
            l.addProperty("id", e.id());
            l.addProperty("at", e.atMs());
            l.addProperty("by", e.by());
            l.addProperty("account", e.accountId());
            l.addProperty("username", e.username());
            l.addProperty("action", e.action());
            try {
                l.add("detail", JsonParser.parseString(e.detail()));
            } catch (RuntimeException ex) {
                l.addProperty("detail", e.detail());
            }
            a.add(l);
        }
        JsonObject o = new JsonObject();
        o.add("log", a);
        return o;
    }

    /** What the give-item form offers: every base in the game, the jewels, the rarities. */
    static JsonObject meta() {
        JsonObject o = new JsonObject();
        JsonArray bases = new JsonArray();
        for (Items.Base b : Items.BASES.values()) {
            JsonObject x = new JsonObject();
            x.addProperty("id", b.id());
            x.addProperty("name", b.name());
            x.addProperty("slot", b.slot());
            x.addProperty("minLevel", b.minLevel());
            x.addProperty("retired", b.retired());
            bases.add(x);
        }
        o.add("bases", bases);
        JsonObject jewels = new JsonObject();
        for (Items.Jewel j : Items.JEWELS.values()) jewels.addProperty(j.id(), j.name());
        o.add("jewels", jewels);
        JsonArray rar = new JsonArray();
        Items.RARITIES.forEach(rar::add);
        o.add("rarities", rar);
        o.addProperty("maxPlus", Items.MAX_PLUS);
        o.addProperty("bagSize", Character.BAG_SIZE);
        o.addProperty("vaultSize", Character.VAULT_SIZE);
        o.addProperty("maxPotions", Character.MAX_POTIONS);
        return o;
    }

    // ------------------------------------------------------------------ changing

    /**
     * {action, by, reason, ...}: gold {amount, where}, jewels {jewel, amount, where}, potions {amount},
     * give_item {base, rarity, ilvl, plus, where}, give_back {item, where}, remove_item {where, key},
     * corpse, kick, ban {hours (0 = for good)}, unban, password {password}.
     */
    JsonObject act(long id, JsonObject req) throws CharacterStore.StoreException {
        Player p = player(id);
        String action = str(req, "action");
        String by = str(req, "by").trim();
        String reason = str(req, "reason").trim();
        if (by.isEmpty() || by.length() > 32) throw new IllegalArgumentException("Who are you? (your name, up to 32 letters, top right)");
        if (reason.length() < 3 || reason.length() > 300) throw new IllegalArgumentException("Write why (3 to 300 letters): it goes to the support log.");
        JsonObject detail = new JsonObject();
        detail.addProperty("reason", reason);
        String msg;
        switch (action) {
            case "gold" -> {
                long amount = req.get("amount").getAsLong();
                boolean vault = "vault".equals(str(req, "where"));
                if (amount == 0 || Math.abs(amount) > 1_000_000_000L) throw new IllegalArgumentException("Amount: not 0, at most a billion.");
                detail.addProperty("amount", amount);
                detail.addProperty("where", vault ? "vault" : "bag");
                msg = edit(p, detail, ch -> {
                    long has = vault ? ch.vaultGold : ch.gold;
                    if (has + amount < 0) throw new IllegalArgumentException("They only have " + has + " gold there.");
                    if (vault) ch.vaultGold += amount;
                    else ch.gold += amount;
                    return (amount > 0 ? "Gave " : "Took ") + Math.abs(amount) + " gold (" + (vault ? "vault" : "carried") + ").";
                });
            }
            case "jewels" -> {
                String jewel = str(req, "jewel");
                int amount = req.get("amount").getAsInt();
                boolean vault = "vault".equals(str(req, "where"));
                if (!Items.JEWELS.containsKey(jewel)) throw new IllegalArgumentException("No jewel " + jewel);
                if (amount == 0 || Math.abs(amount) > 1000) throw new IllegalArgumentException("Amount: not 0, at most 1000.");
                detail.addProperty("jewel", jewel);
                detail.addProperty("amount", amount);
                detail.addProperty("where", vault ? "vault" : "bag");
                String name = Items.JEWELS.get(jewel).name();
                msg = edit(p, detail, ch -> {
                    Map<String, Integer> d = vault ? ch.vaultJewels : ch.jewels;
                    int has = d.getOrDefault(jewel, 0);
                    if (has + amount < 0) throw new IllegalArgumentException("They only have " + has + " " + name + " there.");
                    if (amount > 0 && has == 0 && !vault && ch.bagFull()) throw new IllegalArgumentException("Their bag is full (a new jewel takes a slot).");
                    if (amount > 0 && has == 0 && vault && ch.vaultFull()) throw new IllegalArgumentException("Their vault is full.");
                    d.put(jewel, has + amount);
                    return (amount > 0 ? "Gave " : "Took ") + Math.abs(amount) + " " + name + ".";
                });
            }
            case "potions" -> {
                int amount = req.get("amount").getAsInt();
                if (amount < 0 || amount > Character.MAX_POTIONS) throw new IllegalArgumentException("Potions: 0 to " + Character.MAX_POTIONS);
                detail.addProperty("amount", amount);
                msg = edit(p, detail, ch -> {
                    ch.potions = amount;
                    return "Potions set to " + amount + ".";
                });
            }
            case "give_item" -> {
                String base = str(req, "base");
                String rarity = str(req, "rarity");
                Items.Base b = Items.BASES.get(base);
                if (b == null) throw new IllegalArgumentException("No item " + base);
                if (!Items.RARITIES.contains(rarity)) throw new IllegalArgumentException("No rarity " + rarity);
                int ilvl = Math.max(1, Math.min(100, req.has("ilvl") ? req.get("ilvl").getAsInt() : 1));
                int plus = Math.max(0, Math.min(Items.MAX_PLUS, req.has("plus") ? req.get("plus").getAsInt() : 0));
                JsonObject item;
                synchronized (rng) {
                    item = Items.itemOfBase(base, ilvl, rng, 0, rarity);
                }
                if (plus > 0 && Items.canUpgrade(item)) item.addProperty("plus", plus);
                msg = put(p, detail, item, str(req, "where"), "Gave ");
            }
            case "give_back" -> {
                JsonObject item = Items.fixItem(req.get("item"));
                if (item == null) throw new IllegalArgumentException("That isn't an item.");
                if (req.has("log")) detail.addProperty("from_log", req.get("log").getAsLong());
                msg = put(p, detail, item, str(req, "where"), "Gave back ");
            }
            case "remove_item" -> {
                String where = str(req, "where");
                JsonElement key = req.get("key");
                if (key == null) throw new IllegalArgumentException("Which item?");
                detail.addProperty("where", where);
                detail.add("key", key);
                msg = edit(p, detail, ch -> {
                    JsonObject item = switch (where) {
                        case "bag" -> ch.bag.remove(index(key, ch.bag.size()));
                        case "vault" -> ch.vault.remove(index(key, ch.vault.size()));
                        case "worn" -> {
                            String slot = key.getAsString();
                            JsonObject was = ch.equipment.get(slot);
                            if (was == null) throw new IllegalArgumentException("Nothing worn there.");
                            if (slot.equals("weapon")) {
                                if (Items.isStarter(was)) throw new IllegalArgumentException("That's the starter weapon.");
                                ch.equipment.put("weapon", Items.starterWeapon());
                            } else {
                                ch.equipment.remove(slot);
                            }
                            yield was;
                        }
                        default -> throw new IllegalArgumentException("Where? bag, vault or worn");
                    };
                    detail.add("item", item.deepCopy());  // in the log: it can be given back
                    return "Took away " + Items.str(item, "name", "the item") + plus(item) + ".";
                });
            }
            case "corpse" -> msg = edit(p, detail, ch -> {
                if (!ch.hasCorpse()) throw new IllegalArgumentException("They have no corpse in the tower.");
                Character.Recovery r = ch.recoverCorpse();
                detail.addProperty("items", r.items());
                detail.addProperty("gold", r.gold());
                return "Gave them their corpse: " + r.items() + " items, " + r.gold() + " gold"
                        + (r.left() > 0 ? "; " + r.left() + " items stay in it (bag full)." : ".");
            });
            case "kick" -> {
                boolean was = await(world.kick(id, "Disconnected by support: " + reason));
                if (!was) throw new IllegalArgumentException("They aren't online.");
                msg = "Kicked.";
            }
            case "ban" -> {
                double hours = req.has("hours") ? req.get("hours").getAsDouble() : 0;
                if (hours < 0 || hours > 24 * 365 * 10) throw new IllegalArgumentException("Hours: 0 (for good) up to ten years.");
                long until = hours == 0 ? Long.MAX_VALUE : System.currentTimeMillis() + (long) (hours * 3_600_000L);
                store.setBan(id, new Ban(until, reason, by));
                detail.addProperty("hours", hours);
                boolean kicked = await(world.kick(id, "Banned: " + reason));
                msg = (hours == 0 ? "Banned for good." : "Banned for " + fmtHours(hours) + ".") + (kicked ? " They were online: kicked." : "");
            }
            case "unban" -> {
                if (store.ban(id) == null) throw new IllegalArgumentException("They aren't banned.");
                store.setBan(id, null);
                msg = "Ban lifted.";
            }
            case "password" -> {
                String pass = str(req, "password");
                if (pass.length() < 6 || pass.length() > 64) throw new IllegalArgumentException("Password: 6 to 64 characters.");
                store.setPassword(id, PasswordHasher.hash(pass));
                msg = "New password set. Tell the player through a channel you trust.";  // (never logged)
            }
            default -> throw new IllegalArgumentException("No action " + action);
        }
        detail.addProperty("result", msg);
        store.audit(by, id, action, detail.toString());
        com.towergame.server.util.Metrics.count("support");
        Log.info("support", by + " -> " + p.username() + ": " + action + ": " + msg + " (" + reason + ")");
        JsonObject o = get(id);
        o.addProperty("msg", msg);
        return o;
    }

    /** Puts an item in their bag or vault. */
    private String put(Player p, JsonObject detail, JsonObject item, String where, String verb) {
        boolean vault = "vault".equals(where);
        detail.addProperty("where", vault ? "vault" : "bag");
        detail.add("item", item.deepCopy());
        return edit(p, detail, ch -> {
            if (vault) {
                if (ch.vaultFull()) throw new IllegalArgumentException("Their vault is full.");
                ch.vault.add(item);
            } else if (!ch.addToBag(item)) {
                throw new IllegalArgumentException("Their bag is full: put it in the vault.");
            }
            return verb + Items.str(item, "name", "an item") + plus(item) + " (" + (vault ? "vault" : "bag") + ").";
        });
    }

    private String edit(Player p, JsonObject detail, Function<Character, String> change) {
        World.SupportResult r = await(world.supportEdit(p.accountId(), p.username(), change));
        detail.addProperty("online", r.online());
        return r.msg() + (r.online() ? " They're online: their game shows it now." : "");
    }

    // ------------------------------------------------------------------ bits

    private Player player(long id) throws CharacterStore.StoreException {
        Player p = store.player(id);
        if (p == null) throw new IllegalArgumentException("No account " + id);
        return p;
    }

    private Map<Long, JsonObject> online() {
        return await(world.ask(world::onlineNow));
    }

    private static JsonObject row(Player p, JsonObject online) {
        JsonObject o = new JsonObject();
        o.addProperty("id", p.accountId());
        o.addProperty("username", p.username());
        o.addProperty("level", p.level());
        o.addProperty("gold", p.gold());
        o.addProperty("hasCharacter", p.hasCharacter());
        o.addProperty("created", p.createdMs());
        o.addProperty("lastLogin", p.lastLoginMs());
        o.addProperty("saved", p.savedMs());
        if (p.ban() != null) {
            JsonObject b = new JsonObject();
            b.addProperty("until", p.ban().untilMs() == Long.MAX_VALUE ? 0 : p.ban().untilMs());
            b.addProperty("reason", p.ban().reason());
            b.addProperty("by", p.ban().by());
            o.add("ban", b);
        }
        if (online != null) o.add("online", online);
        return o;
    }

    private static int index(JsonElement key, int size) {
        int i = key.getAsInt();
        if (i < 0 || i >= size) throw new IllegalArgumentException("No item there (it may have moved: reload).");
        return i;
    }

    private static String plus(JsonObject item) {
        int p = (int) Items.num(item, "plus", 0);
        return p > 0 ? " +" + p : "";
    }

    private static String fmtHours(double h) {
        return h < 48 ? (h == Math.floor(h) ? String.valueOf((long) h) : String.valueOf(h)) + " hours" : Math.round(h / 24) + " days";
    }

    private static String str(JsonObject o, String k) {
        JsonElement e = o.get(k);
        return e == null || e.isJsonNull() ? "" : e.getAsString();
    }

    private static <T> T await(java.util.concurrent.CompletableFuture<T> f) {
        try {
            return f.get(WAIT_S, TimeUnit.SECONDS);
        } catch (ExecutionException e) {
            Throwable c = e.getCause();
            if (c instanceof RuntimeException re) throw re;
            throw new IllegalStateException(c.getMessage(), c);
        } catch (TimeoutException e) {
            throw new IllegalStateException("The game server didn't answer in time.");
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new IllegalStateException("interrupted");
        }
    }
}
