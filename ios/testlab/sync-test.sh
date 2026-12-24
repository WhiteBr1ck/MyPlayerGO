#!/bin/bash
# The phone and "the PC" on one account, both ways, on the lab's servers.
# usage: sync-test.sh <simulator> <WebDAV|SMB|…> <run-ui-test>
# <run-ui-test> is a command that runs one test of AccountTests by its name
# on that simulator (environment: PROTO, HANG, PICTURE). The PC is cmd/labsync.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lab=${LAB:-$(dirname "$here")/build/lab}
sim=${1:?simulator}; proto=${2:?WebDAV or SMB}; ui=${3:?command}
export PATH="$PATH:$HOME/.local/bin:/usr/local/go/bin:/opt/homebrew/bin"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
(cd "$here" && go build -o "$work/labsync" ./cmd/labsync) || exit 1
folder=/labsync-$proto; app=io.github.whitebr1ck.myplayergo.ios; film=smb://127.0.0.1/media/电影/pc-film.mkv
id=$(xcrun simctl list devices | grep " $sim (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
bad=0
pc() { "$work/labsync" -data "$work/pc" -proto "$proto" -folder "$folder" "$@" > "$work/pc.json" || { echo "  PC: $*: failed"; bad=1; }; }
phone() { PROTO=$proto "$ui" "$1" > "$work/ui.log" 2>&1 || { echo "  phone: $1 failed"; tail -5 "$work/ui.log"; bad=1; }; }
# What the phone keeps, read from its files.
phone_state() {
  local d; d=$(xcrun simctl get_app_container "$id" $app data)/Library/"Application Support"/data
  python3 - "$d" > "$work/phone.json" <<'P'
import glob,json,os,sys
d=sys.argv[1]; a=json.load(open(d+'/accounts/accounts.json')); me=a['active']
s={}
for f in glob.glob(f'{d}/accounts/{me}/*.json')+glob.glob(d+'/*.json'):
    try: v=json.load(open(f))
    except Exception: continue
    if isinstance(v,dict): s={**v,**s}
p=[x for x in a['profiles'] if x['id']==me][0]
tv=[]
try: tv=[x['name'] for x in json.load(open(f'{d}/accounts/{me}/iptv/iptv.json'))['sources']]
except Exception: pass
g=s.get('settings',{})
raw=''.join(open(f,errors='ignore').read() for f in glob.glob(f'{d}/accounts/{me}/sync/*.json'))
print(json.dumps({'history':[{'path':h['path'],'position':h['positionSec']} for h in s.get('history') or []],'favorites':s.get('favoriteIds'),'folders':[x['path'] for x in s.get('shortcuts') or []],
 'servers':[{'name':x['name'],'user':x.get('username',''),'needsLogin':x.get('needsLogin',False)} for x in s.get('servers') or []],'accent':g.get('accent'),'theme':g.get('theme'),'bluray':g.get('blurayMenuEnabled'),'tv':tv,
 'account':{'name':p['name'],'error':p.get('syncError',''),'synced':p.get('lastSynced')},'ledgerHasPaths':'/private/var' in raw or 'd:/films' in raw}))
P
}
want() { # <what> <pc|phone> <python expression over s>
  if python3 -c "
import json,sys
s=json.load(open('$work/$2.json'))
pos=lambda p: next((h['position'] for h in s['history'] if h['path']==p),None)
film='$film'
sys.exit(0 if ($3) else 1)"; then echo "  ok     $1"; else echo "  WRONG  $1"; python3 -c "print(open('$work/$2.json').read()[:1500])"; bad=1; fi
}
cloud() { python3 - "$lab/media$folder" <<'P'
import json,os,sys
d=sys.argv[1]; l=os.listdir(d); f=[x for x in l if x.startswith('MyPlayerGO-') and x.endswith('.json')]
assert len(f)==1, l
raw=open(d+'/'+f[0]).read(); json.loads(raw)
assert '/private/var' not in raw and '/var/mobile' not in raw and 'CoreSimulator' not in raw, 'a path of the phone is in the account'
print('  ok     the account\'s file is whole, without a path of the phone; left over:', len(l)-1)
P
[ $? = 0 ] || bad=1; }

echo "== $proto: the PC makes the account, a fresh phone signs in"
"$work/labsync" -data "$work/pc" -proto "$proto" -folder "$folder" clean 2>/dev/null
pc new anna geheim7; phone testPhoneSignsIn; phone_state
want "history, favourites, settings and playlist arrive" phone "pos(film)==600 and 'pc-1' in s['favorites'] and s['accent']=='teal' and s['theme']=='dark' and s['tv']==['PC TV']"
want "the servers can be opened: their logins came along" phone "len(s['servers'])==2 and all(v['user']=='test' and not v['needsLogin'] for v in s['servers'])"
want "nothing of the PC's own disks, no disc menus" phone "not s['folders'] and pos(r'D:\\Films\\local.mkv') is None and not s['bluray'] and not s['ledgerHasPaths']"

want "上次同步 is the phone's time" phone "abs(__import__('time').mktime(__import__('time').strptime(s['account']['synced'],'%Y-%m-%d %H:%M'))-__import__('time').time())<300"

echo "== the PC goes on, the phone syncs"
pc play "$film" 1234; pc fav pc-9; pc unfav pc-1; pc set accent blue; pc sync
phone testPhoneSyncsNow; phone_state
want "place, favourite, removal and accent" phone "pos(film)==1234 and 'pc-9' in s['favorites'] and 'pc-1' not in s['favorites'] and s['accent']=='blue'"

echo "== a film on the phone, then the phone is put away"
phone testPhoneWatchesAndLeaves; pc sync
want "the PC knows the place, without the app being opened again" pc "any(h['position']>5 and 'H264' in h['path'] for h in s['history'])"
want "the PC's own things are untouched" pc "s['folders']==[r'D:\\Films'] and pos(r'D:\\Films\\local.mkv')==60 and s['bluray'] and s['theme']=='dark'"
cloud
seen=$(python3 -c "import json;print(next((h['path'] for h in json.load(open('$work/pc.json'))['history'] if 'H264' in h['path']),''))")

echo "== both changed it: the later one wins"
pc play "$seen" 50
phone testPhoneWatchesAndLeaves; pc sync
want "the phone was later" pc "pos('$seen') is not None and pos('$seen')!=50"
pc play "$seen" 4000; pc sync; phone testPhoneSyncsNow; phone_state
want "the PC was later" phone "pos('$seen')==4000"

echo "== leaving and coming back five times"
phone testPhoneLeavesOften; cloud; phone_state
want "no error on the account" phone "s['account']['error']==''"

echo "== the server hangs while the phone is put away"
gate=$(echo "$proto" | tr A-Z a-z)
HANG=$gate phone testPhoneWatchesAndLeaves; sleep 25
curl -s "http://127.0.0.1:18700/fail?proto=$gate&mode=ok" > /dev/null
cloud
phone testPhoneSyncsNow; phone_state; pc sync
want "the next sync copes" phone "s['account']['error']==''"
cloud

echo "== the account's file is gone (stopped between removing and renaming)"
rm -f "$lab/media$folder"/MyPlayerGO-anna-*.json
phone testPhoneSyncsNow; pc sync; phone testPhoneSyncsNow; phone_state
want "the phone has everything" phone "pos(film)==1234 and 'pc-9' in s['favorites'] and len(s['servers'])==2"
want "the PC has everything" pc "pos(film)==1234 and pos(r'D:\\Films\\local.mkv')==60 and s['folders']==[r'D:\\Films'] and len(s['servers'])==2 and s['tv']==['PC TV']"
cloud
[ $bad = 0 ] && echo "$proto: all right" || echo "$proto: WRONG"
exit $bad
