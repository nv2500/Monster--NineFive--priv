source "$SRC_DIR/scripts/utils/common_utils.sh"
source "$SRC_DIR/scripts/utils/module_utils.sh"
source "$SRC_DIR/scripts/utils/smali_utils.sh"

MODPATH="$SRC_DIR/unica/mods/bassquality"

# Speaker-bass tuning adapted from the EliteUI Audio Quality pack for
# p3s (unica/tmp/EliteUI-Audio-Quality-p3s, by parra_esteb_n), reduced
# to the parts that affect phone-speaker playback on r9s:
#
# vendor/etc/mixer_paths.xml (Cirrus CS35L41 amp, both channels):
#   - top-level defaults: Boost Enable on, VPBR retuned to intervene
#     later and gentler (attack 3dB, max attenuation 1, slower
#     200ms release / 30ms wait, threshold 2.900) so bass is not
#     pumped/cut by the protection circuit on sustained notes.
#   - dev-speaker2 / dev-dual-speaker paths: Left (bottom speaker)
#     VPBR disabled explicitly with the codec's "Disabled" enum
#     string (the donor pack used "0", which is not a valid enum
#     name for this control and would fail to apply).
#
# vendor/etc/dolby/dax-default.xml:
#   - Dynamic/speaker: volmax-boost 3.
#   - Movie/Music/Voice speaker endpoints: volume leveler targets
#     lowered (-256/-224 -> -280/-248) for headroom.
#   - speaker tuning audio-optimizer bands: donor values (stock
#     low-band cuts removed, documented midrange scoop so bass is
#     not masked). The Dolby regulator remains enabled, so speaker
#     excursion/distortion protection still applies.
#
# Deliberately NOT taken from the donor pack:
#   - mixer_gains.xml: ~99% of its churn is mic capture gain
#     (VTS DMIC / HPF disable) plus earpiece-call gain; unrelated
#     to speaker bass and a clipping/noise risk.
#   - the TXSE4 call-reference route addition (mic reference path,
#     not playback).
#
# Edits are anchored text replacements on the stock r9s vendor
# files already in the work dir, with hard assertions: if a future
# base changes these values the build fails instead of silently
# shipping stock tuning.

LOG_STEP_IN "- Applying Elite speaker bass tuning"

python3 - "$WORK_DIR" << 'PYEOF' || ABORT "Failed to apply bass quality tuning"
import re, sys
import xml.etree.ElementTree as ET

WORK_DIR = sys.argv[1] if len(sys.argv) > 1 else ""

def fail(msg):
    print(f"bassquality: {msg}", file=sys.stderr)
    sys.exit(1)

# ------------------------------------------------------------------
# mixer_paths.xml: CS35L41 top-level defaults (both amp channels)
# ------------------------------------------------------------------
mp = f"{WORK_DIR}/vendor/etc/mixer_paths.xml"
try:
    s = open(mp).read()
except OSError as e:
    fail(f"cannot read {mp}: {e}")

ctl_pairs = [
    ("Left Boost Enable", "Disabled", "Enabled"),
    ("Right Boost Enable", "Disabled", "Enabled"),
    ("Left VPBR Release Rate", "5ms", "200ms"),
    ("Right VPBR Release Rate", "5ms", "200ms"),
    ("Left VPBR Wait", "10ms", "30ms"),
    ("Right VPBR Wait", "10ms", "30ms"),
    ("Left VPBR Attack Volume", "1dB", "3dB"),
    ("Right VPBR Attack Volume", "1dB", "3dB"),
    ("Left VPBR Max Attenuation", "2", "1"),
    ("Right VPBR Max Attenuation", "2", "1"),
    ("Left VPBR Threshold 1", "2.687", "2.900"),
    ("Right VPBR Threshold 1", "2.687", "2.900"),
]

for name, old, new in ctl_pairs:
    pat = re.compile(r'(<ctl name="' + re.escape(name) + r'" value=")' + re.escape(old) + r'(" */>)')
    s, n = pat.subn(r'\g<1>' + new + r'\g<2>', s)
    if n == 0:
        # already at target value (idempotent re-run)?
        pat_new = re.compile(r'<ctl name="' + re.escape(name) + r'" value="' + re.escape(new) + r'" */>')
        if not pat_new.search(s):
            fail(f"anchor not found for {name}={old} in mixer_paths.xml")
        print(f"  {name}: already {new}, skipping")
    else:
        print(f"  {name}: {old} -> {new} ({n}x)")

# dev-speaker2 / dev-dual-speaker: disable Left VPBR in the path
for path_name in ("dev-speaker2", "dev-dual-speaker"):
    m = re.search(r'<path name="' + path_name + r'">.*?</path>', s, re.S)
    if not m:
        fail(f"speaker path {path_name} not found in mixer_paths.xml")
    block = m.group(0)
    if 'Left VPBR Enable' in block:
        print(f"  {path_name}: Left VPBR Enable already set, skipping")
        continue
    anchor = re.search(r'([ \t]*)<ctl name="Left Boost Enable" value="Enabled" */>', block)
    if not anchor:
        fail(f"Left Boost Enable anchor not found in {path_name}")
    indent = anchor.group(1)
    ins = anchor.group(0) + f'\n{indent}<ctl name="Left VPBR Enable" value="Disabled" />'
    block = block[:anchor.start()] + ins + block[anchor.end():]
    s = s[:m.start()] + block + s[m.end():]
    print(f"  {path_name}: + Left VPBR Enable=Disabled")

try:
    ET.fromstring(s)
except ET.ParseError as e:
    fail(f"mixer_paths.xml would become malformed: {e}")
open(mp, "w").write(s)
print("  mixer_paths.xml updated")

# ------------------------------------------------------------------
# dolby/dax-default.xml
# ------------------------------------------------------------------
dx = f"{WORK_DIR}/vendor/etc/dolby/dax-default.xml"
try:
    d = open(dx).read()
except OSError as e:
    fail(f"cannot read {dx}: {e}")

def speaker_endpoint_slice(text, profile_name):
    pm = re.search(r'<profile[^>]*name="' + re.escape(profile_name) + r'"[^>]*>', text)
    if not pm:
        fail(f"profile {profile_name} not found in dax-default.xml")
    em = re.search(r'<endpoint_type[^>]*id="speaker"[^>]*>.*?</endpoint_type>', text[pm.end():], re.S)
    if not em:
        fail(f"speaker endpoint not found for profile {profile_name}")
    start = pm.end() + em.start()
    return start, pm.end() + em.end()

# Dynamic/speaker: volmax-boost 0 -> 3 (first occurrence in endpoint)
a, b = speaker_endpoint_slice(d, "Dynamic")
seg = d[a:b]
seg2, n = re.subn(r'(<volmax-boost value=")0(" */>)', r'\g<1>3\g<2>', seg, count=1)
if n == 0 and '<volmax-boost value="3"' not in seg:
    fail("volmax-boost anchor not found in Dynamic/speaker endpoint")
d = d[:a] + seg2 + d[b:]
print(f"  Dynamic/speaker: volmax-boost -> 3")

# Movie/Music/Voice speaker endpoints: leveler targets down 24 units
for prof in ("Movie", "Music", "Voice"):
    a, b = speaker_endpoint_slice(d, prof)
    seg = d[a:b]
    seg_new, n1 = re.subn(r'(<volume-leveler-in-target value=")-256(" */>)', r'\g<1>-280\g<2>', seg)
    seg_new, n2 = re.subn(r'(<volume-leveler-out-target value=")-224(" */>)', r'\g<1>-248\g<2>', seg_new)
    if (n1 == 0 and '-280' not in seg_new) or (n2 == 0 and '-248' not in seg_new):
        fail(f"volume-leveler anchor not found in {prof}/speaker endpoint")
    d = d[:a] + seg_new + d[b:]
    print(f"  {prof}/speaker: volume-leveler targets -> -280/-248")

# speaker tuning: audio-optimizer bands -> donor Elite values
bands = [
    (47, 0, 0), (141, 0, 0), (234, 0, 0), (328, 0, 0), (469, 0, 0),
    (656, 0, 0), (844, 0, 0), (1031, 0, 0), (1313, 1, -20),
    (1688, -2, -2), (2250, -34, -24), (3000, -40, -24),
    (3750, -41, -24), (4688, -41, -24), (5813, -41, -24),
    (7125, -41, -24), (9000, -41, -24), (11250, -40, -22),
    (13875, -1, -11), (19688, 103, 0),
]
tm = re.search(r'<tuning name="speaker"[^>]*>', d)
if not tm:
    fail('tuning name="speaker" not found in dax-default.xml')
bm = re.search(r'<audio-optimizer-bands>.*?</audio-optimizer-bands>', d[tm.end():], re.S)
if not bm:
    fail("audio-optimizer-bands not found in speaker tuning")
inner = "\n" + "".join(
    f'        <band_optimizer frequency="{f}" gain_left="{l}" gain_right="{r}" />\n'
    for f, l, r in bands) + "      "
start = tm.end() + bm.start()
end = tm.end() + bm.end()
d = d[:start] + "<audio-optimizer-bands>" + inner + "</audio-optimizer-bands>" + d[end:]
print("  speaker tuning: audio-optimizer bands -> Elite values (20 bands)")

try:
    ET.fromstring(d)
except ET.ParseError as e:
    fail(f"dax-default.xml would become malformed: {e}")
open(dx, "w").write(d)
print("  dax-default.xml updated")
PYEOF

LOG_STEP_OUT
