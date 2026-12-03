# irowitness

자신의 파일을 검색해 주는 도구다. 정확한 단어로 찾는 방식(ripgrep)과 의미로 찾는 방식(ck)을 동시에 쓰고, 결과는 전부 `파일:줄번호` 형태로 돌아오기 때문에 바로 열어 확인할 수 있다. 여러 폴더를 대조해서 어떤 주장이 맞는지 검증하는 기능도 들어 있다. 파이썬 표준 라이브러리 외에 필요한 것은 없다. 검색 엔진이 고장 나거나 빠져 있으면 조용히 빈 결과를 주는 대신 stderr에 경고를 남기고 종료 코드 3으로 끝낸다.

## 설치

python3(3.11 이상)과 ripgrep이 필요하다. 의미 기반 검색까지 쓰려면 ck를 추가로 설치한다.

```bash
install -m 755 irowitness ~/.local/bin/irowitness
```

## 설정

검색할 폴더는 `~/.config/irowitness/corpora.json`에 적는다(`$IROWITNESS_CONFIG`로 경로를 바꿀 수 있다).

```json
{
  "notes": { "path": "~/notes", "ck_indexed": false, "rg_pattern": "\\.(md|txt)$" },
  "docs":  { "path": "~/docs",  "ck_indexed": true,  "rg_pattern": "true" }
}
```

- `ck_indexed: true`로 두면 ripgrep과 함께 ck(어휘 검색 + 의미 검색)도 돌아가고, 두 결과를 한 순위로 합친다. `false`면 정확한 단어 검색만 한다.
- `rg_pattern`은 어떤 파일 이름을 검색할지 가려낸다. `"true"`면 전부 검색한다.
- 설정 파일이 없으면 현재 디렉터리를 검색한다.

## 사용법

```bash
irowitness query "how to build agent workflows"   # 개념으로 묻기
irowitness query MigrationRunner                  # 식별자 그대로 찾기
irowitness query "deploy checklist" --json --explain
irowitness validate "the cache is enabled"        # 여러 폴더를 대조해 주장 검증
irowitness validate "the cache is enabled" --json
irowitness validate --path ~/notes/deploy.md "migration"   # 파일 하나만 확인
irowitness discover                               # 폴더와 인덱스 상태 보기
```

종료 코드: `0`은 결과가 있거나 주장이 뒷받침된 경우(유효 점수 50 이상이고 뒷받침하는 폴더가 하나 이상), `1`은 결과가 없거나 뒷받침이 부족한 경우, `2`는 입력이 잘못된 경우, `3`은 검색 엔진 상태가 나쁜 경우(자세한 내용은 stderr). 검색 결과마다 두 검색 방식이 같은 파일을 찾았는지 표시한다(● 둘 다, ◐ 중간, ○ 낮음). 모든 결과에 `파일:줄번호`가 붙는다.

## 주장 검증

`irowitness validate "<주장>"`은 가벼운 근거 확인 도구일 뿐, 사실 검증기가 아니다. 동작 방식은 이렇다.

1. 주장에서 의미 있는 단어만 골라낸 뒤(불용어와 흔한 단어 제외) 설정된 모든 폴더를 검색한다.
2. 폴더마다 찾아낸 파일을 최대 25개까지 열어, 8줄짜리 창을 4줄씩 밀면서 훑는다.
3. 창 안에 핵심 단어의 70% 이상이 들어 있으면 근거로 인정한다. 단어는 꼭 그대로 일치해야 한다. 비슷한 말이나 어형 변화는 세지 않는다.
4. 근거로 인정된 창에 `not`, `never`, `no longer`, `replaced`, `retired` 같은 부정이나 철회를 뜻하는 말이 있으면 모순으로, 없으면 뒷받침으로 센다. 한 파일에 둘 다 있으면 모순 쪽을 택한다.

유효 점수:

```
validity = clamp(0, 100, 50 * supporting_corpora - 25 * conflicting_files)
```

**0%가 나왔다는 뜻은 "주장이 틀렸다"가 아니라 "근거를 찾지 못했다"일 뿐이다.** 점수만 보고 판단하지 말고 결과에 붙은 `파일:줄번호`를 직접 열어 보기 바란다. `--json`을 붙이면 주장, 점수, 뒷받침한 폴더, 모순된 근거, 근거 목록(폴더, 파일, 줄, 판정, 발췌) 등을 내보낸다.

## 테스트

```bash
bash tests/smoke.sh
bash tests/test_validate.sh
```

## 설계 원칙

- **고장 나면 시끄럽게 알린다.** 엔진이 없거나 깨져도 빈 결과를 주지 않는다. 조용한 실패는 "답을 못 찾았다"를 "그런 건 없다"로 바꿔 버리고, 에이전트는 그걸 믿고 움직인다.
- **같은 질문에는 같은 답.** 폴더당 한 번만 수집하고 중간에 줄 수를 자르지 않아, 실행할 때마다 순위가 흔들리지 않는다. 점수는 인덱스가 아니라 파일 내용(앞부분 256KB)을 보고 매기며, 언급만 한 파일보다 정의가 있는 파일을 앞세운다.
- **그럴듯한 말보다 교차 확인.** 한 폴더의 말만 듣지 않고 여러 폴더가 같은 사실을 말하는지 세고, 서로 어긋나는 내용은 숨기지 않고 보여 준다.

## 앞으로

오래된 결과에 낡음 표시하기, 최신 파일에 가중치 주기, 일반 검색 결과에 발췌문 보여 주기.

## 라이선스

MIT 라이선스다. [LICENSE](LICENSE) 파일 참조.
