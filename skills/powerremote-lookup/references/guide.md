# PowerRemote 서버 조회 가이드

## 별칭 관리

전체 목록과 개별 프로필은 현재 Windows 계정의 PowerShell 7에서 확인한다. 이 조회는 로컬에서 실행된다.

```powershell
Get-RemoteProfile | Format-Table Name, HostName, Port, UserName, Authentication
Get-RemoteProfile web01
```

새 별칭을 등록하기 전에 목록에서 같은 이름이 있는지 확인한다. 아래 예시 중 사용할 인증 방식 하나를 고른다.

```powershell
# 비밀번호로 등록
Set-RemoteProfile web01 -HostName server.example.com -UserName ops

# OpenSSH 개인키로 등록
Set-RemoteProfile web01 -HostName server.example.com -UserName ops -IdentityFile "$env:USERPROFILE\.ssh\id_ed25519"
```

기본 포트는 22이며 다른 포트는 `-Port`로 지정한다. 처음 등록할 때는 표시된 호스트 키 지문을 서버 관리자가 제공한 값과 비교하고 일치하면 `yes`를 입력한다. 이미 별도로 확인한 지문은 `-SshFingerprint`로 지정할 수 있다. 비밀번호나 개인키 암호는 대화형 PowerShell에서 직접 입력한다.

등록 결과는 `Get-RemoteProfile web01`로 확인한다. 접속도 확인하려면 `Enter-RemoteSsh web01`을 실행한다.

## 서버 조회

Windows PowerShell 7에서 저장 별칭으로 접속한다. 아래 예시의 `$lookup`은 이 스킬의 `scripts/Invoke-PowerRemoteLookup.ps1` 절대 경로다. 사용자 계정의 기본 설치 경로에서는 다음과 같이 실행한다.

```powershell
$lookup = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.codex/skills/powerremote-lookup/scripts/Invoke-PowerRemoteLookup.ps1'
& $lookup -Name web01 -Operation Connect
& $lookup -Name web01 -Operation List -Path /var/log
& $lookup -Name web01 -Operation Find -Path /var/log -Query '*.log' -Limit 20
& $lookup -Name web01 -Operation Read -Path /var/log/messages -Limit 30
& $lookup -Name web01 -Operation Search -Path /var/log/messages -Query 'ERROR' -Limit 20
```

| 요청 | 하네스 범위 |
| --- | --- |
| `Connect` | 원격 셸에서 짧은 응답 한 줄 확인 |
| `List` | 지정 디렉터리의 바로 아래 항목 |
| `Find` | 지정 디렉터리 아래 세 단계까지 파일명 패턴 검색 |
| `Read` | 지정 일반 파일의 처음 일부 |
| `Search` | 지정 일반 파일의 처음 1 MiB에서 고정 문자열 검색 |

기본 결과 한도는 50줄이며 `-Limit`으로 최대 200줄까지 요청할 수 있다. 출력은 최대 32 KiB이고 세션은 한 번의 조회 후 닫힌다. 빈 결과는 해당 조회 범위 안에서 일치하는 항목이 없었다는 뜻이다.

예를 들어 “web01 서버에서 `/var/log` 아래 `*.log` 파일 이름 20개만 찾아줘”라고 지시하면 된다. 사람이 직접 셸을 열려면 `Enter-RemoteSsh web01`을 사용하고 작업이 끝나면 `exit`한다.

## 명령 실행

사용자가 실행을 요청한 명령을 배열로 전달한다. 연결 한 번으로 순서대로 실행하며 `cd`와 환경 변수가 다음 명령에도 이어진다.

```powershell
& $lookup -Name web01 -Operation Run -Command @('pwd', 'cd /tmp', 'pwd', 'uname -s')
```

`Results`에서 각 명령의 순번, 종료 코드, 출력과 잘림 여부를 확인한다. stdout과 stderr는 합쳐서 기록하며, 명령마다 `-Limit` 줄과 32 KiB까지 반환한다. 앞 명령의 성공이 다음 명령의 전제라면 한 항목 안에서 `&&`로 연결한다. `Completed`가 거짓이면 결과가 확인된 명령까지만 보고하고, 나머지 명령은 서버 상태를 확인한 뒤 판단한다.
