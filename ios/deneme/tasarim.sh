#!/bin/sh
# Ekranlar yalnızca sistem yazı biçimlerini ve ortak parçaları kullanmalı (TASARIM.md).
# Pasaport'un çizimleri (PassportArt.swift) bunun dışındadır.
cd "$(dirname "$0")/../GPXerTracker" || exit 2
if grep -nE '\.system\(size|system\(\.[a-zA-Z0-9]+, *weight|\.kerning|\.tracking\(|width\(\.condensed|LinearGradient|\.gradient|RoundedRectangle|uppercased\(' $(ls GPXerTracker/Ekranlar/*.swift Widget/*.swift | grep -v PassportArt); then
  echo "TASARIM.md'ye uymayan görünüm" >&2
  exit 1
fi
