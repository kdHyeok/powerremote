# PowerRemote

Windows PowerShell에서 저장한 별칭으로 SSH에 접속합니다. 함께 설치되는 Codex 스킬은 명시적으로 요청받은 서버 조회와 명령 실행에 저장 별칭을 사용합니다.

## Codex에 설정 맡기기

Windows에서 로컬 터미널을 사용할 수 있는 Codex에 아래처럼 요청하세요.

> 이거 세팅해줘. https://github.com/kdHyeok/powerremote

설치 요청을 받은 Codex는 아래 **설치** 절차에 따라 저장소 루트의 `Install.ps1`을 실행하세요. 이 스크립트가 현재 Windows 사용자에게 **PowerRemote PowerShell 모듈과 `$powerremote-lookup` Codex 스킬을 함께 설치**합니다.

설치 후 새 PowerShell 7에서 `Get-Command Enter-RemoteSsh -ErrorAction Stop`으로 모듈을 확인하고, 설치 스크립트가 출력한 스킬 경로에 `SKILL.md`가 있는지 확인하세요. 스킬은 새 Codex 세션에서 사용하고, SSH 별칭 등록은 사용자가 접속 정보를 제공하고 요청할 때 진행하세요.

## 설치

Windows PowerShell 7.4 이상과 Windows OpenSSH Client가 필요합니다. 저장소를 내려받은 뒤 PowerShell 7에서 실행합니다.

```powershell
git clone https://github.com/kdHyeok/powerremote.git
Set-Location powerremote
.\Install.ps1
```

Git 없이 설치하려면 GitHub에서 **Code → Download ZIP**을 선택하고 압축을 푼 폴더에서 `.\Install.ps1`을 실행합니다. 모듈과 스킬은 현재 사용자에게 설치됩니다. 설치 후 새 PowerShell과 새 Codex 세션에서 사용합니다.

## 별칭 등록과 접속

```powershell
Set-RemoteProfile web01 -HostName server.example.com -UserName ops
Get-RemoteProfile
Enter-RemoteSsh web01
```

서버 주소와 계정 이름은 본인 환경에 맞게 바꿉니다. 처음 등록할 때 호스트 키 지문을 서버 관리자에게 받은 값과 비교합니다. 비밀번호는 PowerShell에서 직접 입력합니다. 키로 접속하려면 등록할 때 `-IdentityFile`로 OpenSSH 개인키 경로를 지정합니다. 각 사용자의 저장 인증은 Windows 계정에 연결됩니다.

Codex에서 “`$powerremote-lookup`으로 web01 서버의 `/var/log` 아래 로그 파일을 찾아줘”처럼 요청할 수 있습니다. [스킬 가이드](skills/powerremote-lookup/references/guide.md)에 조회와 단일 세션 명령 실행 예시가 있습니다.

`PowerRemote.AskPass.exe`의 소스와 빌드 명령은 [모듈 문서](PowerRemote/README.md)에 있습니다.
