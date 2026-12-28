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
track() { # file title artist album disc track
    mkdir -p "$(dirname "$work/music/$1")"
    ffmpeg -nostdin -loglevel error -f lavfi -i sine=duration=2 \
        -metadata title="$2" -metadata artist="$3" -metadata album_artist="$3" \
        -metadata album="$4" -metadata disc="$5" -metadata track="$6" "$work/music/$1"
}
track Alpha/Double/a.flac Zulu Alpha Double 1 1
track Alpha/Double/b.flac Mike Alpha Double 1 2
track Alpha/Double/c.flac Yankee Alpha Double 2 1
track Alpha/Double/d.flac Bravo Alpha Double 2 2
track Beta/Single/a.mp3 Solo Beta Single 1 1
ffmpeg -nostdin -loglevel error -f lavfi -i color=red:size=300x300 -frames:v 1 "$work/music/Alpha/Double/cover.jpg"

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
api POST Users/New '{"Name":"bob","Password":"bob-password"}' > /dev/null
# No online metadata: lookups for made-up albums are slow and would make the tests depend on other sites.
options=$(jq -n --arg path "$work/music" '{LibraryOptions: {
    PathInfos: [{Path: $path}],
    TypeOptions: ["MusicArtist", "MusicAlbum", "Audio"] | map({Type: ., MetadataFetchers: [], ImageFetchers: []})
}}')
api POST 'Library/VirtualFolders?name=Music&collectionType=music&refreshLibrary=false' "$options"

items() { api GET "Items?userId=$user&recursive=true&includeItemTypes=$1"; }
id_of() { items "$1" | jq -er --arg name "$2" '.Items[] | select(.Name == $name).Id'; }
scanned() { # Tracks are listed under their file names until their tags are read.
    items Audio | jq -e '([.Items[].Name] | sort) == ["Bravo", "Mike", "Solo", "Yankee", "Zulu"] and all(.Items[]; .AlbumId)' &&
        items MusicAlbum | jq -e '.Items[] | select(.Name == "Double").ImageTags.Primary'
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
