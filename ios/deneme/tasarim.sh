#!/bin/sh
# Ekranlar yalnızca sistem yazı biçimlerini ve ortak parçaları kullanmalı (TASARIM.md).
# Pasaport'un ve Canlı Etkinlik'in çizimleri (PassportArt.swift, LiveArt.swift) bunun dışındadır.
cd "$(dirname "$0")/../GPXerTracker" || exit 2
if grep -nE '\.system\(size|system\(\.[a-zA-Z0-9]+, *weight|\.kerning|\.tracking\(|width\(\.condensed|LinearGradient|\.gradient|RoundedRectangle|uppercased\(' $(ls GPXerTracker/Ekranlar/*.swift Widget/*.swift | grep -vE 'PassportArt|LiveArt'); then
  echo "TASARIM.md'ye uymayan görünüm" >&2
  exit 1
fi
