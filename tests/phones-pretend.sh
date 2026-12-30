#!/bin/sh
# Stands in for bmc-phone in test_phones.cpp: writes down what it is told and gives fixed answers.
D=$PRETEND_DIR
echo start >> $D/heard
while read -r l; do
  echo "$l" >> $D/heard
  case $l in
    *'"look"'*true*) echo '{"near":[{"id":"A","name":"Pixel","kind":"mobile","model":"Google"}]}'; echo '{"ask":{"id":"q1","who":"Pixel","names":["a.jpg"],"count":1,"size":5}}' ;;
    *'"send"'*) echo '{"moving":{"id":"m1","out":true,"who":"Pixel","state":"asking","done":0,"total":9,"count":1}}' ;;
    *'"stop"'*) echo '{"moving":{"id":"m1","out":true,"who":"Pixel","state":"stopped","done":0,"total":9,"count":1}}' ;;
    *'"camera"'*true*) echo '{"camera":{"on":true,"address":"https://x","square":["1"],"phone":"","fps":0,"problem":""}}' ;;
    *'"knock"'*) exit 3 ;;
  esac
done
echo end >> $D/heard
