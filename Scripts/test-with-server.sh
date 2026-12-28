#!/usr/bin/env bash
# Runs the EphyraKit tests against a throwaway Jellyfin server with a small generated library.
# Needs swift, curl, jq, ffmpeg and tar with xz. Extra arguments go to `swift test`.
set -euo pipefail

version=12.2
sha256=cfa4a6afb24dac543cf73419305772937f96df8f537f2bd221587e224875c4b7
port=${EPHYRA_TEST_PORT:-18096}
url=http://127.0.0.1:$port
root=$(cd "$(dirname "$0")/.." && pwd)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/ephyra/jellyfin-$version
work=$(mktemp -d)
server=

cleanup() {
    if [ -n "$server" ]; then
        kill "$server" 2>/dev/null || true
        wait "$server" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT

if [ ! -d "$cache" ]; then
    echo "Downloading Jellyfin $version"
    curl -fsSL -o "$work/jellyfin.tar.xz" \
        "https://repo.jellyfin.org/files/server/linux/stable/v$version/amd64/jellyfin_$version-amd64.tar.xz"
    echo "$sha256  $work/jellyfin.tar.xz" | sha256sum --check --quiet
    mkdir "$work/unpacked"
    tar -xJf "$work/jellyfin.tar.xz" -C "$work/unpacked"
    mkdir -p "$(dirname "$cache")"
    mv "$work/unpacked/jellyfin" "$cache"
fi
export no_proxy=127.0.0.1 NO_PROXY=127.0.0.1

# Titles sort differently from track order, so wrong ordering shows up.
track() { # file title artist album disc track [date]
    local file=$work/${library:-music}/$1
    local flac=
    [[ $file != *.flac ]] || flac=1
    mkdir -p "$(dirname "$file")"
    # A little noise keeps the FLAC files near 220 kbps, whichever ffmpeg makes them. A test needs 128 to 320.
    ffmpeg -nostdin -loglevel error -f lavfi -i 'aevalsrc=0.125*sin(880*PI*t)+0.0001*(random(0)*2-1):d=2' \
        ${flac:+-sample_fmt s16} \
        -metadata title="$2" -metadata artist="$3" -metadata album_artist="$3" \
        -metadata genre="${genre:-Jazz}" -metadata album="$4" -metadata disc="$5" -metadata track="$6" ${7:+-metadata date="$7"} "$file"
}
track Alpha/Double/a.flac Zulu Alpha Double 1 1
track Alpha/Double/b.flac Mike Alpha Double 1 2
track Alpha/Double/c.flac Yankee Alpha Double 2 1
track Alpha/Double/d.flac Bravo Alpha Double 2 2
track Beta/Single/a.mp3 Solo Beta Single 1 1
printf '[00:00.50]First line\n[00:01.00]Second line\n' > "$work/music/Beta/Single/a.lrc"
track Beta/Older/a.mp3 Papa Beta Older 1 1 2001
printf '[00:00.50]<00:00.50>Two <00:00.80>words\n[00:01.20]<00:01.20>Then <00:01.40>three <00:01.60>more\n' > "$work/music/Beta/Older/a.lrc"
track Beta/Newer/a.mp3 Quebec Beta Newer 1 1 2011-03-06
genre=Ambient track Gamma/Converted/a.opus Oscar Gamma Converted 1 1
# A second library, which has an artist and a genre in common with the first.
library=more track Alpha/Second/a.flac India Alpha Second 1 1
library=more genre=Rock track Delta/Third/a.flac Hotel Delta Third 1 1
library=more genre=Rock track Delta/Fourth/a.flac apple Delta Fourth 1 1
ffmpeg -nostdin -loglevel error -f lavfi -i color=red:size=300x300 -frames:v 1 "$work/music/Alpha/Double/cover.jpg"
printf '<album><title>Double</title><plot>First paragraph.\n\nSecond paragraph.</plot></album>' > "$work/music/Alpha/Double/album.nfo"

mkdir -p "$work/config"
cat > "$work/config/network.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<NetworkConfiguration><InternalHttpPort>$port</InternalHttpPort><AutoDiscovery>false</AutoDiscovery></NetworkConfiguration>
XML
"$cache/jellyfin" --nowebclient --ffmpeg "$(command -v ffmpeg)" --datadir "$work/data" \
    --configdir "$work/config" --cachedir "$work/cache" --logdir "$work/log" > "$work/server.log" 2>&1 &
server=$!

token=
api() { # method path [json]
    curl -fsS -m 20 -X "$1" "$url/$2" -H 'Content-Type: application/json' ${3:+-d "$3"} \
        -H "Authorization: MediaBrowser Client=\"Setup\", Device=\"Setup\", DeviceId=\"setup\", Version=\"1\"${token:+, Token=\"$token\"}"
}
wait_for() { # description command...
    local what=$1 deadline=$((SECONDS + 60))
    shift
    until "$@" > /dev/null 2>&1; do
        if [ $SECONDS -ge $deadline ] || ! kill -0 "$server" 2>/dev/null; then
            echo "Gave up waiting for $what. Server log:" >&2
            tail -n 40 "$work/server.log" >&2
            exit 1
        fi
        sleep 0.5
    done
}

wait_for "the server" api GET Startup/User
api POST Startup/User '{"Name":"alice","Password":"alice-password"}'
api POST Startup/Complete
auth=$(api POST Users/AuthenticateByName '{"Username":"alice","Pw":"alice-password"}')
token=$(jq -r .AccessToken <<< "$auth")
user=$(jq -r .User.Id <<< "$auth")
# A profile picture for alice only.
ffmpeg -nostdin -loglevel error -f lavfi -i color=blue:size=64x64 -frames:v 1 "$work/alice.png"
base64 -w0 "$work/alice.png" | curl -fsS -m 20 "$url/UserImage?userId=$user" -H 'Content-Type: image/png' --data-binary @- \
    -H "Authorization: MediaBrowser Client=\"Setup\", Device=\"Setup\", DeviceId=\"setup\", Version=\"1\", Token=\"$token\""
api POST Users/New '{"Name":"bob","Password":"bob-password"}' > /dev/null
api POST Users/New '{"Name":"carol","Password":"carol-password"}' > /dev/null
api POST Users/New '{"Name":"dave","Password":"dave-password"}' > /dev/null
api POST Users/New '{"Name":"frank","Password":"frank-password"}' > /dev/null
# An administrator, as alice is, but with playlists of their own.
grace=$(api POST Users/New '{"Name":"grace","Password":"grace-password"}' | jq -r .Id)
erin=$(api POST Users/New '{"Name":"erin","Password":"erin-password"}' | jq -r .Id)
# No online metadata: lookups for made-up albums are slow and would make the tests depend on other sites.
options() { jq -n --arg path "$work/$1" '{LibraryOptions: {
    PathInfos: [{Path: $path}],
    TypeOptions: ["MusicArtist", "MusicAlbum", "Audio"] | map({Type: ., MetadataFetchers: [], ImageFetchers: []})
}}'; }
api POST 'Library/VirtualFolders?name=Music&collectionType=music&refreshLibrary=false' "$(options music)"
api POST 'Library/VirtualFolders?name=More&collectionType=music&refreshLibrary=false' "$(options more)"

# Comes first in the list of libraries. The server's own list of latest items depends on that.
mkdir -p "$work/films"
api POST 'Library/VirtualFolders?name=Films&collectionType=movies&refreshLibrary=false' \
    "$(jq -n --arg path "$work/films" '{LibraryOptions: {PathInfos: [{Path: $path}]}}')"

items() { api GET "Items?userId=$user&recursive=true&includeItemTypes=$1&fields=Genres,Overview"; }
id_of() { items "$1" | jq -er --arg name "$2" '.Items[] | select(.Name == $name).Id'; }
scanned() { # Tracks are listed under their file names until their tags are read.
    items Audio | jq -e '([.Items[].Name] | sort) == ["Bravo", "Hotel", "India", "Mike", "Oscar", "Papa", "Quebec", "Solo", "Yankee", "Zulu", "apple"] and all(.Items[]; .AlbumId)' &&
        items MusicAlbum | jq -e '.Items[] | select(.Name == "Double") | .ImageTags.Primary and .Overview and (.Genres | length > 0)'
}
# The server drops a scan request while its own startup scan is running, so ask again whenever it is idle.
scanned_or_rescan() {
    scanned && return
    if api GET ScheduledTasks | jq -e '.[] | select(.Key == "RefreshLibrary").State == "Idle"'; then
        api POST Library/Refresh
    fi
    return 1
}
wait_for "the library scan" scanned_or_rescan

# Only erin sees the second library.
folders=$(api GET Library/VirtualFolders | jq '[.[] | select(.Name != "More").ItemId]')
for id in $(api GET Users | jq -r --arg erin "$erin" '.[].Id | select(. != $erin)'); do
    policy=$(api GET "Users/$id" | jq --argjson folders "$folders" \
        '.Policy | .EnableAllFolders = false | .EnabledFolders = $folders')
    [ "$id" = "$grace" ] && policy=$(jq '.IsAdministrator = true' <<< "$policy")
    api POST "Users/$id/Policy" "$policy"
done

solo=$(id_of Audio Solo)
yankee=$(id_of Audio Yankee)
double=$(id_of MusicAlbum Double)
# Yankee has more plays; Solo was played last.
for id in "$yankee" "$yankee" "$solo"; do
    body="{\"ItemId\":\"$id\",\"PlaySessionId\":\"setup\",\"PositionTicks\":20000000}"
    api POST Sessions/Playing "$body"
    api POST Sessions/Playing/Stopped "$body"
    sleep 0.2
done
api POST "UserFavoriteItems/$double?userId=$user" > /dev/null
api POST "UserFavoriteItems/$solo?userId=$user" > /dev/null
api POST Playlists "{\"Name\":\"Mix\",\"Ids\":[\"$yankee\",\"$solo\",\"$yankee\"],\"UserId\":\"$user\",\"MediaType\":\"Audio\"}" > /dev/null
api POST Playlists "{\"Name\":\"Films\",\"Ids\":[],\"UserId\":\"$user\",\"MediaType\":\"Video\"}" > /dev/null

EPHYRA_TEST_SERVER=$url swift test --package-path "$root/EphyraKit" "$@"
