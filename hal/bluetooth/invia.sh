#!/usr/bin/env bash
# Porta hal/bluetooth/ nell'albero AOSP del server (specchio di vendor/chuwiandroid/bluetooth/).
# Il tablet non ha rsync: si passa da tar su ssh. Da lanciare dalla radice del progetto.
set -Eeuo pipefail
SERVER=${SERVER:-192.168.0.2}
DEST=/media/CHUWI-ANDROID/aosp/vendor/chuwiandroid/bluetooth
cd "$(dirname "$0")/../.."
tar -C hal/bluetooth --exclude=invia.sh -cf - . | ssh "$SERVER" "rm -rf $DEST.nuovo && mkdir -p $DEST.nuovo && tar -C $DEST.nuovo -xf - && rm -rf $DEST && mv $DEST.nuovo $DEST"
echo "inviato in $SERVER:$DEST"
