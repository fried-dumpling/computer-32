// Headless runner for the Digital CPU circuit (uses Digital.jar as a library).
//
//   javac -cp Digital.jar -d build Sim.java
//   java -cp "Digital.jar;build" Sim <circuit.dig> <program.bin> <keys> [maxHalfCycles]
//
// keys     : one key is fed each time the program prints "> " (\n allowed)
// options (-Dname=value, before Sim) :
//   dip=x,y;f.dig@x,y  DipSwitches turned on before the model is built: x,y in the top circuit,
//                  f.dig@x,y in subcircuit f (default -560,-1640 = clock mux select of the old cpu-test.dig;
//                  "dip=" turns none on). A position without a DipSwitch is an error.
//   set=E=1,run=1  top-level inputs ("set=" : none)
//   at=H:k=v,...;H:k=v  change top-level inputs at half cycle H (e.g. at=0:E=0,boot=1;10:E=1,boot=0)
//   csv=file       dump every model signal (probes, In/Out) each half cycle
//   csvFrom=N      start the dump at half cycle N (default 0)
//   csvKey=N       or start the dump when the N-th key (1-based) is fed
//   banner=text    text printed once at reset; seeing it again = restart (default none = no restart check)
//   stopRestart=1  stop shortly after a restart is detected (default 1)
//   stall=N        stop when PC, com1 and com2 (stallCols=a,b,...) keep their value N halves (default 2000, 0 = off)
//   idle=N         stop after N halves without terminal output (default 0 = off)
//   maxOut=N       stop when the terminal output reaches N characters (default 0 = off; a restart loop)
//   maxRepeat=N    stop when the last N output characters are all the same (default 0 = off; "AAAA...")
//   limitSkip=abc  characters maxOut and maxRepeat ignore (e.g. "." for a loop that prints dots until an IRQ)
//   tap=top;f.dig;f.dig:net=label,net  Probe on every Tunnel net of those circuits (label T_<net> for top,
//                  f/<net> otherwise), or only on the listed nets (=label renames it, e.g. PCS=PC)
//   probe=f.dig@x,y=name;...  extra Probe on an unnamed net point (f = top or a subcircuit file)
//   cols=a,b,...   with csv : dump only these signals
//   zseed=N|zero   floating (high-Z) bits normally read as fresh random bits on every read (new Random() per
//                  value, so every run differs). N : seeded per value in node order, zero : always 0
//   delta=file     like csv but only changes: header "names...", then "half col value" per changed signal
//   hash=file      write one hash of all signals per half cycle ("half hash"), to find where two runs diverge
//   lines=1       keys is a '|' separated list of lines; one whole line + \n is fed per prompt
//   rom=file       ROMs that load boot/rom.bin (in romCircuit, default rom-test.dig) load this file instead
//
// server mode : java -cp "Digital.jar;build" Sim -server
//   one run per stdin line: "RUN\t<outfile>\t<k=v>\t...\t--\t<circuit>\t<program>\t<keys>\t<maxHalf>"
//   (the options above as k=v, then the usual arguments; tab separated). the run's stdout goes to <outfile>,
//   the answer on stdout is "OK" or "ERR <msg>" (stack trace on stderr). the loaded circuit is kept while the
//   circuit file, its mtime and dip/tap/probe/pinprobe stay the same; every run builds a new model from it.
import de.neemann.digital.cli.CircuitLoader;
import de.neemann.digital.core.*;
import de.neemann.digital.core.element.Keys;
import de.neemann.digital.core.wiring.Clock;
import de.neemann.digital.draw.elements.VisualElement;
import de.neemann.digital.gui.ProgramMemoryLoader;
import de.neemann.digital.gui.components.terminal.*;

import java.io.*;
import java.util.*;

public class Sim {
    static final String[] OPTS = {"dip", "set", "at", "csv", "csvFrom", "csvKey", "banner", "stopRestart", "stall",
            "stallCols", "idle", "maxOut", "maxRepeat", "limitSkip", "tap", "probe", "pinprobe", "cols", "zseed", "delta", "hash", "lines", "rom", "romCircuit"};

    public static void main(String[] a) throws Exception {
        if (a.length > 0 && a[0].equals("-server")) { server(); return; }
        run(a, load(a[0]));
    }

    // -server : one run per stdin line (see the header), answer "OK" / "ERR <msg>" on stdout
    static void server() throws IOException {
        PrintStream reply = System.out;
        BufferedReader in = new BufferedReader(new InputStreamReader(System.in));
        String key = null;
        CircuitLoader cl = null;
        for (String line; (line = in.readLine()) != null; ) {
            String[] f = line.split("\t", -1);
            if (!f[0].equals("RUN") || f.length < 3) { reply.println("ERR bad request"); reply.flush(); continue; }
            for (String o : OPTS) System.clearProperty(o);
            int i = 2;
            for (; i < f.length && !f[i].equals("--"); i++) {
                int e = f[i].indexOf('=');
                System.setProperty(f[i].substring(0, e), f[i].substring(e + 1));
            }
            String[] args = Arrays.copyOfRange(f, Math.min(i + 1, f.length), f.length);
            try (PrintStream out = new PrintStream(new BufferedOutputStream(new FileOutputStream(f[1])), false)) {
                System.setOut(out);
                File dig = new File(args[0]);
                StringBuilder k = new StringBuilder(dig.getAbsolutePath()).append('|').append(dig.lastModified());
                for (String o : new String[]{"dip", "tap", "probe", "pinprobe"}) k.append('|').append(System.getProperty(o));
                if (!k.toString().equals(key)) { key = null; cl = null; ROM_ORIG.clear(); cl = load(args[0]); key = k.toString(); }
                run(args, cl);
                out.flush();
                System.setOut(reply);
                reply.println("OK");
            } catch (Throwable t) {
                System.setOut(reply);
                t.printStackTrace();
                reply.println("ERR " + String.valueOf(t).replace('\n', ' ').replace('\r', ' '));
                key = null;     // a failed load may have left the circuit half changed
            }
            reply.flush();
        }
    }

    // load the circuit and apply the options that change it (dip, tap, probe, pinprobe)
    static CircuitLoader load(String dig) throws Exception {
        CircuitLoader cl = new CircuitLoader(new File(dig));
        Set<String> dips = new LinkedHashSet<>(Arrays.asList(System.getProperty("dip", "-560,-1640").split(";")));
        dips.remove("");
        for (String d : new ArrayList<>(dips)) {    // x,y = top circuit, f.dig@x,y = a subcircuit
            String[] fp = d.contains("@") ? d.split("@") : new String[]{"top", d};
            de.neemann.digital.draw.elements.Circuit ci = fp[0].equals("top") ? cl.getCircuit()
                    : ((de.neemann.digital.draw.library.ElementTypeDescriptionCustom)
                    cl.getLibrary().getElementType(fp[0])).getCircuit();
            for (VisualElement ve : ci.getElements())
                if (ve.getElementName().equals("DipSwitch") && (ve.getPos().x + "," + ve.getPos().y).equals(fp[1])) {
                    ve.getElementAttributes().set(Keys.DIP_DEFAULT, true);
                    dips.remove(d);
                }
        }
        // a moved DipSwitch would leave the clock unconnected and the run would silently do nothing
        if (!dips.isEmpty()) throw new IllegalArgumentException("no DipSwitch at " + dips + " (-Ddip=x,y;...)");

        // tap=top;load-buffer-debug.dig;...  : add a Probe on every Tunnel net of those circuits
        // (top = the main circuit). Probe label = T_<net> (top) or <file>/<net>.
        String tap = System.getProperty("tap");
        if (tap != null)
            for (String which : tap.split(";")) {
                // which:net[=label],net... : only those nets (label default <prefix><net>)
                Map<String, String> only = null;
                if (which.contains(":")) {
                    only = new HashMap<>();
                    for (String nl : which.substring(which.indexOf(':') + 1).split(",")) {
                        String[] p = nl.split("=");
                        only.put(p[0], p.length > 1 ? p[1] : null);
                    }
                    which = which.substring(0, which.indexOf(':'));
                }
                de.neemann.digital.draw.elements.Circuit ci;
                String prefix;
                if (which.equals("top")) { ci = cl.getCircuit(); prefix = "T_"; }
                else {
                    ci = ((de.neemann.digital.draw.library.ElementTypeDescriptionCustom)
                            cl.getLibrary().getElementType(which)).getCircuit();
                    prefix = which.replace(".dig", "") + "/";
                }
                Set<String> seen = new HashSet<>();
                List<VisualElement> add = new ArrayList<>();
                for (VisualElement ve : ci.getElements())
                    if (ve.getElementName().equals("Tunnel")) {
                        String n = ve.getElementAttributes().get(Keys.NETNAME);
                        if ((only == null || only.containsKey(n)) && seen.add(n)) {
                            String l = only != null && only.get(n) != null ? only.get(n) : prefix + n;
                            add.add(new VisualElement("Probe").setPos(ve.getPos())
                                    .setAttribute(Keys.LABEL, l).setShapeFactory(cl.getShapeFactory()));
                        }
                    }
                if (only != null && !seen.containsAll(only.keySet())) {
                    Set<String> miss = new TreeSet<>(only.keySet()); miss.removeAll(seen);
                    throw new IllegalArgumentException("tap: no tunnel " + miss + " in " + which);
                }
                for (VisualElement ve : add) ci.add(ve);
            }

        // probe=file.dig@x,y=label;top@x,y=label  : a Probe at a pin/wire point (for unnamed nets)
        String probe = System.getProperty("probe");
        if (probe != null)
            for (String p : probe.split(";")) {
                String[] fl = p.split("=");
                String[] wp = fl[0].split("@");
                String[] xy = wp[1].split(",");
                de.neemann.digital.draw.elements.Circuit ci = wp[0].equals("top") ? cl.getCircuit()
                        : ((de.neemann.digital.draw.library.ElementTypeDescriptionCustom)
                        cl.getLibrary().getElementType(wp[0])).getCircuit();
                ci.add(new VisualElement("Probe").setPos(new de.neemann.digital.draw.graphics.Vector(
                                Integer.parseInt(xy[0]), Integer.parseInt(xy[1])))
                        .setAttribute(Keys.LABEL, fl[1]).setShapeFactory(cl.getShapeFactory()));
            }

        // pinprobe=f.dig@Elem@x,y.pin=label;...  : Probe exactly on an element pin (safe for unnamed nets)
        String pinprobe = System.getProperty("pinprobe");
        if (pinprobe != null)
            for (String p : pinprobe.split(";")) {
                String[] fl = p.split("=");
                String[] parts = fl[0].split("@");          // file, Elem, "x,y.pin"
                String[] xyPin = parts[2].split("\\.");
                String[] xy = xyPin[0].split(",");
                de.neemann.digital.draw.elements.Circuit ci = parts[0].equals("top") ? cl.getCircuit()
                        : ((de.neemann.digital.draw.library.ElementTypeDescriptionCustom)
                        cl.getLibrary().getElementType(parts[0])).getCircuit();
                de.neemann.digital.draw.graphics.Vector at = null;
                for (VisualElement ve : ci.getElements())
                    if (ve.getElementName().equals(parts[1]) && ve.getPos().x == Integer.parseInt(xy[0])
                            && ve.getPos().y == Integer.parseInt(xy[1]))
                        for (de.neemann.digital.draw.elements.Pin pn : ve.getPins())
                            if (pn.getName().equals(xyPin[1])) at = pn.getPos();
                if (at == null) throw new IllegalArgumentException("pin not found: " + fl[0]);
                ci.add(new VisualElement("Probe").setPos(at).setAttribute(Keys.LABEL, fl[1])
                        .setShapeFactory(cl.getShapeFactory()));
            }

        return cl;
    }

    static void run(String[] a, CircuitLoader cl) throws Exception {
        String prog = a[1], keys = a[2].replace("\\n", "\n");
        boolean lines = System.getProperty("lines") != null;
        String[] items = keys.isEmpty() ? new String[0] : lines ? keys.split("\\|") : keys.split("");
        long maxHalf = a.length > 3 ? Long.parseLong(a[3]) : 2_000_000;

        // rom=file  : ROMs whose data file is boot/rom.bin read this file instead (romCircuit=rom-test.dig),
        // so runs with different programs can go at the same time. ROM_ORIG keeps each ROM's own file, so a
        // later run on the same loaded circuit (-server) still finds it
        String rom = System.getProperty("rom");
        if (rom != null) {
            File romFile = new File(rom).getAbsoluteFile();
            if (!romFile.isFile()) throw new IllegalArgumentException("no rom file " + romFile);
            de.neemann.digital.draw.elements.Circuit ci = ((de.neemann.digital.draw.library.ElementTypeDescriptionCustom)
                    cl.getLibrary().getElementType(System.getProperty("romCircuit", "rom-test.dig"))).getCircuit();
            int n = 0;
            for (VisualElement ve : ci.getElements()) {
                File f = ROM_ORIG.computeIfAbsent(ve, v -> v.getElementAttributes().get(Keys.LAST_DATA_FILE));
                if (f != null && f.getName().equals("rom.bin")) {
                    ve.getElementAttributes().set(Keys.LAST_DATA_FILE, romFile);
                    n++;
                }
            }
            if (n == 0) throw new IllegalArgumentException("no ROM with rom.bin in " + System.getProperty("romCircuit", "rom-test.dig"));
        }

        long tm0 = System.nanoTime();
        Model m = cl.createModel();
        long tm1 = System.nanoTime();
        if (!prog.equals("-"))      // "-" : ROMs load their own files (autoReload)
            new ProgramMemoryLoader(new File(prog), true).preInit(m);

        // prompts and banners are counted as the characters arrive, so a long output is not rescanned every half
        String banner = System.getProperty("banner", "");
        StringBuilder out = new StringBuilder();
        int[] seen = {0, 0};    // prompts ("> "), banners
        for (Terminal t : m.findNode(Terminal.class))
            t.setTerminalInterface(new TerminalInterface() {
                public void addChar(char c) {
                    out.append(c); System.out.print(c); System.out.flush();
                    if (endsWith(out, "> ")) seen[0]++;
                    if (!banner.isEmpty() && endsWith(out, banner)) seen[1]++;
                }
                public String getText() { return out.toString(); }
            });
        StringBuilder kb = new StringBuilder();
        List<Keyboard> kbds = m.findNode(Keyboard.class);
        for (Keyboard k : m.findNode(Keyboard.class))
            k.setKeyboard(new Keyboard.KeyboardInterface() {
                public int getChar() { return kb.length() > 0 ? kb.charAt(0) : 0; }
                public void deleteFirstChar() { if (kb.length() > 0) kb.deleteCharAt(0); }
            });

        String zseed = System.getProperty("zseed");
        if (zseed != null) System.err.println("zseed: " + seedHighZ(m, zseed) + " values");
        long tm2 = System.nanoTime();
        // Model.doStep catches errors such as a BurnException (short circuit), only fires ERROR_OCCURRED
        // and closes the model: catch the first one so the run stops with "stop: ERROR <msg>"
        final Exception[] err = {null};
        m.addObserver(ev -> { if (ev.getType() == ModelEventType.ERROR_OCCURRED && err[0] == null) err[0] = ev.getCause(); },
                ModelEventType.ERROR_OCCURRED);
        m.init();
        for (String kv : System.getProperty("set", "E=1,run=1").split(",")) {
            if (kv.isEmpty()) continue;     // set= : no top-level inputs (e.g. E/run are DipSwitches)
            String[] p = kv.split("=");
            m.getInput(p[0]).setValue(Long.parseLong(p[1]));
        }
        m.doStep();

        PrintWriter csv = null;
        List<Signal> sigs = m.getSignals();
        if (System.getProperty("cols") != null) {   // cols=a,b,c : dump only these signals
            Set<String> want = new HashSet<>(Arrays.asList(System.getProperty("cols").split(",")));
            List<Signal> f = new ArrayList<>();
            for (Signal s : sigs) if (want.contains(s.getName())) f.add(s);
            sigs = f;
        }
        String csvName = System.getProperty("csv");
        long csvFrom = Long.parseLong(System.getProperty("csvFrom", "0"));
        int csvKey = Integer.parseInt(System.getProperty("csvKey", "0"));
        if (csvName != null) {
            csv = new PrintWriter(new BufferedWriter(new FileWriter(csvName)));
            StringBuilder h = new StringBuilder("half");
            for (Signal s : sigs) h.append(',').append(s.getName());
            csv.println(h);
        }
        boolean dumping = csvName != null && csvKey == 0;
        PrintWriter delta = null;
        String[] last = new String[sigs.size()];
        if (System.getProperty("delta") != null) {
            delta = new PrintWriter(new BufferedWriter(new FileWriter(System.getProperty("delta"))));
            StringBuilder hd = new StringBuilder();
            for (Signal s : sigs) hd.append(s.getName()).append(' ');
            delta.println(hd.toString().trim());
        }
        PrintWriter hash = System.getProperty("hash") == null ? null
                : new PrintWriter(new BufferedWriter(new FileWriter(System.getProperty("hash"))));

        boolean stopRestart = !System.getProperty("stopRestart", "1").equals("0");
        // stall : stop when the watched signals (PC and the commit flags) keep their value this many halves
        // (halt, deadlock); idle : stop after this many halves without terminal output (e.g. jmp $ at the end)
        long stall = Long.parseLong(System.getProperty("stall", "2000"));
        long idle = Long.parseLong(System.getProperty("idle", "0"));
        int maxOut = Integer.parseInt(System.getProperty("maxOut", "0"));
        int maxRepeat = Integer.parseInt(System.getProperty("maxRepeat", "0"));
        String limitSkip = System.getProperty("limitSkip", "");
        int repeat = 0, counted = 0;
        char lastC = 0;
        List<ObservableValue> watch = new ArrayList<>();
        Set<String> watchNames = new LinkedHashSet<>(Arrays.asList(System.getProperty("stallCols", "PC,com1,com2").split(",")));
        for (Signal s : m.getSignals()) if (watchNames.contains(s.getName())) watch.add(s.getValue());
        if (stall > 0 && watch.isEmpty()) System.err.println("stall: none of " + watchNames + " found, stall check off");
        ObservableValue pcSig = null;
        for (Signal s : m.getSignals()) if (s.getName().equals("PC")) pcSig = s.getValue();
        long watchHash = 0, lastChange = 0, lastOut = 0;
        int outLen = 0;
        String stop = err[0] != null ? digitalError(err[0], -1) : "";
        ObservableValue c = m.getClocks().get(0).getClockOutput();
        long t0 = System.currentTimeMillis();
        int ki = 0, prompts = 0;
        long restartAt = -1, h;
        TreeMap<Long, String> at = new TreeMap<>();
        if (System.getProperty("at") != null)
            for (String e : System.getProperty("at").split(";")) {
                String[] p = e.split(":", 2);
                at.put(Long.parseLong(p[0]), p[1]);
            }
        for (h = 0; h < maxHalf && stop.isEmpty(); h++) {
            if (at.containsKey(h))
                for (String kv : at.get(h).split(",")) {
                    String[] p = kv.split("=");
                    m.getInput(p[0]).setValue(Long.parseLong(p[1]));
                }
            c.setBool(!c.getBool());
            m.doStep();
            if (err[0] != null) { stop = digitalError(err[0], h); break; }
            if (dumping && h >= csvFrom) {
                StringBuilder r = new StringBuilder().append(h);
                for (Signal s : sigs) r.append(',').append(fmt(s.getValue()));
                csv.println(r);
            }
            if (delta != null)
                for (int i = 0; i < last.length; i++) {
                    String v = fmt(sigs.get(i).getValue());
                    if (!v.equals(last[i])) { delta.println(h + " " + i + " " + v); last[i] = v; }
                }
            if (hash != null) {   // FNV-1a over value and high-Z of every signal
                long x = 0xcbf29ce484222325L;
                for (Signal s : sigs) {
                    ObservableValue v = s.getValue();
                    x = (x ^ v.getValueHighZIsZero()) * 0x100000001b3L;   // does not draw random bits
                    x = (x ^ v.getHighZ()) * 0x100000001b3L;
                }
                hash.println(h + " " + Long.toHexString(x));
            }
            if (seen[0] > prompts && endsWith(out, "> ")) {
                prompts = seen[0];
                if (ki < items.length) {
                    kb.append(items[ki++]).append(lines ? "\n" : "");
                    for (Keyboard k : kbds) k.hasChanged();   // like KeyboardDialog: re-evaluate av
                    m.doStep();
                    if (err[0] != null) { stop = digitalError(err[0], h); break; }
                    if (csvName != null && ki == csvKey) dumping = true;
                } else { stop = " keys used up"; break; }
            }
            if (restartAt < 0 && seen[1] > 1) {
                restartAt = h;
                System.out.print("\n[RESTART at half " + h + "]\n");
            }
            if (stopRestart && restartAt >= 0 && h > restartAt + 200) { stop = " restart"; break; }
            if (out.length() != outLen) {
                for (int i = outLen; i < out.length(); i++) {
                    char ch = out.charAt(i);
                    if (limitSkip.indexOf(ch) >= 0) continue;
                    counted++;
                    repeat = ch == lastC ? repeat + 1 : 1;
                    lastC = ch;
                }
                outLen = out.length(); lastOut = h;
                if (maxOut > 0 && counted >= maxOut) { stop = " maxOut " + maxOut; break; }
                if (maxRepeat > 0 && repeat >= maxRepeat) { stop = " maxRepeat " + maxRepeat; break; }
            }
            if (idle > 0 && h - lastOut >= idle) { stop = " idle " + idle; break; }
            if (stall > 0 && !watch.isEmpty()) {
                long x = 0xcbf29ce484222325L;
                for (ObservableValue v : watch)
                    x = ((x ^ v.getValueHighZIsZero()) * 0x100000001b3L ^ v.getHighZ()) * 0x100000001b3L;
                if (x != watchHash) { watchHash = x; lastChange = h; }
                else if (h - lastChange >= stall) { stop = " stall " + stall; break; }
            }
        }
        System.err.printf("[time model=%.2fs seed=%.2fs sim=%.2fs halves=%d]%n", (tm1 - tm0) / 1e9,
                (tm2 - tm1) / 1e9, (System.currentTimeMillis() - t0) / 1e3, h);
        if (csv != null) csv.close();
        if (hash != null) hash.close();
        if (delta != null) delta.close();
        System.out.println("\n[half=" + h + " keysFed=" + ki + " ms=" + (System.currentTimeMillis() - t0)
                + (restartAt >= 0 ? " RESTART@" + restartAt : "")
                + (pcSig != null ? " PC=" + fmt(pcSig) : "") + (stop.isEmpty() ? "" : " stop:" + stop) + "]");
    }

    // print a Digital error to stderr (for a short circuit also the circuit file and the values on the
    // net, the only hint which net it was); returns the stop text
    static String digitalError(Exception e, long h) {
        System.err.println("DIGITAL ERROR at half " + h + ": " + e);
        if (e instanceof BurnException) {
            BurnException be = (BurnException) e;
            System.err.println("  origin: " + be.getOrigin());
            for (ObservableValue v : be.getValues())
                System.err.println("  value: bits=" + v.getBits() + " val=" + fmt(v) + " " + v);
        }
        return " ERROR " + String.valueOf(e.getMessage()).replace('\n', ' ').replace('\r', ' ');
    }

    static final Map<VisualElement, File> ROM_ORIG = new IdentityHashMap<>();

    static boolean endsWith(StringBuilder s, String suffix) {
        int n = s.length() - suffix.length();
        return n >= 0 && s.indexOf(suffix, n) == n;
    }

    static String fmt(ObservableValue v) {
        if (v.isHighZ()) return "Z";
        if (v.getHighZ() != 0)      // partly floating: value bits + z mask (getValue would draw random bits)
            return Long.toHexString(v.getValueHighZIsZero()) + "z" + Long.toHexString(v.getHighZ());
        return Long.toHexString(v.getValue());
    }

    // Replace ObservableValue.random of every value reachable from the model nodes.
    static int seedHighZ(Model m, String mode) throws Exception {
        java.lang.reflect.Field rf = ObservableValue.class.getDeclaredField("random");
        rf.setAccessible(true);
        long base = mode.equals("zero") ? 0 : Long.parseLong(mode);
        Set<Object> seen = Collections.newSetFromMap(new IdentityHashMap<>());
        int[] n = {0};
        for (Object node : m.getNodes()) walk(node, 0, seen, rf, mode.equals("zero"), base, n);
        return n[0];
    }

    static void walk(Object o, int depth, Set<Object> seen, java.lang.reflect.Field rf, boolean zero, long base, int[] n) throws Exception {
        if (o == null || depth > 4 || !seen.add(o)) return;
        if (o instanceof ObservableValue) {
            rf.set(o, zero ? new Random() { protected int next(int bits) { return 0; } } : new Random(base * 1000003 + n[0]));
            n[0]++;
            return;
        }
        if (o instanceof Object[]) { for (Object e : (Object[]) o) walk(e, depth + 1, seen, rf, zero, base, n); return; }
        if (o instanceof Iterable) { for (Object e : (Iterable<?>) o) walk(e, depth + 1, seen, rf, zero, base, n); return; }
        if (!o.getClass().getName().startsWith("de.neemann.digital.core")) return;
        // only Digital's own classes: java.base fields (e.g. Enum.name of External's Application.Type) are not accessible
        for (Class<?> c = o.getClass(); c != null && c.getName().startsWith("de.neemann.digital.core"); c = c.getSuperclass())
            for (java.lang.reflect.Field f : c.getDeclaredFields()) {
                if (java.lang.reflect.Modifier.isStatic(f.getModifiers()) || f.getType().isPrimitive()) continue;
                f.setAccessible(true);
                walk(f.get(o), depth + 1, seen, rf, zero, base, n);
            }
    }
}
