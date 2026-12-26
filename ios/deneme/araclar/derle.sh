# derle.sh: son iPhone işinde "Derle" adımı bitince sonucu ve hataları yazar
R=repos/mylifer/GPXer/actions; SHA=$(git rev-parse HEAD)
for i in $(seq 1 100); do ID=$(gh api "$R/workflows/ios.yml/runs?head_sha=$SHA" --jq '.workflow_runs[0].id // empty'); [ -n "$ID" ] && break; sleep 10; done
for i in $(seq 1 100); do
  L=$(gh api $R/runs/$ID/jobs --jq '.jobs[]|select(.name|test("^Derleme$"))|"\(.id) \(.status) " + ([.steps[]|select(.name=="Derle")|"\(.status) \(.conclusion)"]|join(""))')
  case "$L" in *"completed success"*) echo "RUN $ID derlendi"; exit;; *"completed "*) break;; esac; sleep 20
done
echo "RUN $ID $L"; J=${L%% *}
for i in $(seq 1 20); do gh api $R/runs/$ID/jobs --jq '.jobs[]|select(.name|test("^Derleme$"))|.status' | grep -q completed && break; sleep 10; done
gh api $R/jobs/$J/logs | sed 's/^[^ ]* //' | grep -E "error:|warning: var|fatal" | sort -u | cut -c1-300 | head -60
