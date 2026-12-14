"""One-time export of the reference roster into Godot resources under data/.

Run from this folder: python3 export_godot_data.py
After this, data/ is the source of truth: edit the .tres files, not this script.
Writes data/traits/trait_tree.tres, data/traits/awakening_tuning.tres,
data/stands/<id>/profile.tres, data/stands/stand_roster.tres, tests/canon_builds.tres.
"""
import json, os
import allsim as A
from stands_all import P

ROOT = '../../..'

def slug(name):
    return name.lower().replace("'", "").replace(' ', '_')

def write(path, text):
    path = os.path.join(ROOT, path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', newline='\n') as f:
        f.write(text)

def header(class_name, script):
    return ('[gd_resource type="Resource" script_class="%s" format=3]\n\n'
            '[ext_resource type="Script" path="res://scripts/awakening/%s" id="1_script"]\n\n'
            '[resource]\nscript = ExtResource("1_script")\n') % (class_name, script)

def sdict(d):
    return '{\n' + ',\n'.join('&"%s": %s' % (k, v) for k, v in d.items()) + '\n}'

roots = A.roots
branches = A.BR
names = {slug(n): n for n in roots + [b for b, _, _ in branches]}

write('data/traits/trait_tree.tres', header('TraitTree', 'trait_tree.gd')
      + 'tree_version = 1\n'
      + 'roots = Array[StringName]([%s])\n' % ', '.join('&"%s"' % slug(r) for r in roots)
      + 'branches = Array[StringName]([%s])\n' % ', '.join('&"%s"' % slug(b) for b, _, _ in branches)
      + 'branch_roots = Dictionary[StringName, PackedStringArray](%s)\n'
        % sdict({slug(b): 'PackedStringArray("%s", "%s")' % (slug(a), slug(c)) for b, a, c in branches})
      + 'display_names = Dictionary[StringName, String](%s)\n'
        % sdict({k: '"%s"' % v for k, v in names.items()})
      + 'root_cap = 5\nbranch_cap = 4\nunlock_threshold = 2\nbudget = %d\n' % A.BUDGET)

write('data/traits/awakening_tuning.tres', header('AwakeningTuning', 'awakening_tuning.gd')
      + 'era_bonus = 1.1\nimplied_root_share = 0.5\ncalibration_min = 0.8\ncalibration_max = 1.2\n'
      + 'calibration_step_exponent = 0.04\ncalibration_min_share = 0.0001\n')

calib = json.load(open('calib.json'))
for s, (era, w) in P.items():
    write('data/stands/%s/profile.tres' % slug(s), header('StandProfile', 'stand_profile.gd')
          + 'stand_id = &"%s"\n' % slug(s)
          + 'display_name = "%s"\n' % s
          + 'era = %d\n' % era
          + 'weights = Dictionary[StringName, int](%s)\n' % sdict({slug(k): x for k, x in w.items()})
          + 'calibration = %r\n' % calib[s])

ext = ['[ext_resource type="Script" path="res://scripts/awakening/stand_roster.gd" id="1_script"]',
       '[ext_resource type="Script" path="res://scripts/awakening/stand_profile.gd" id="2_profile"]']
refs = []
for i, s in enumerate(P):
    ext.append('[ext_resource type="Resource" path="res://data/stands/%s/profile.tres" id="p%d"]' % (slug(s), i))
    refs.append('ExtResource("p%d")' % i)
write('data/stands/stand_roster.tres',
      '[gd_resource type="Resource" script_class="StandRoster" format=3]\n\n' + '\n'.join(ext)
      + '\n\n[resource]\nscript = ExtResource("1_script")\n'
      + 'profiles = Array[ExtResource("2_profile")]([%s])\n' % ', '.join(refs))

BB = json.load(open('best_builds_th2.json'))
builds = {slug(s): '{%s}' % ', '.join('&"%s": %d' % (slug(k), x) for k, x in BB[s][1].items()) for s in P}
write('tests/canon_builds.tres', header('CanonBuildSet', 'canon_build_set.gd')
      + 'builds = Dictionary[StringName, Dictionary](%s)\n' % sdict(builds))
print('exported', len(P), 'profiles')
