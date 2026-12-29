# PowerRemote

Windows PowerShell 7.4 이상에서 저장한 별칭으로 SSH에 접속합니다. Windows OpenSSH Client가 필요합니다. 사용자용 모듈 폴더에 설치하면 새 PowerShell에서 명령이 자동으로 로드됩니다.

## 접속

```powershell
Enter-RemoteSsh web01
```

AI에도 같은 Windows 계정의 대화형 PowerShell 터미널에서 이 명령을 실행하도록 지시하면 됩니다. 저장된 자격 증명으로 로그인하며, SSH에서 `exit`를 입력하면 PowerShell로 돌아옵니다. 이전 버전에서 SFTP로 등록한 SSH 별칭도 기존 접속 정보로 사용할 수 있습니다.

## 등록

```powershell
Set-RemoteProfile web01 -HostName server.example.com
Set-RemoteProfile webkey -HostName server.example.com -UserName ops -IdentityFile "$env:USERPROFILE\.ssh\id_ed25519"
```

처음 등록할 때 표시되는 호스트 키 지문을 서버 관리자에게 받은 값과 확인한 뒤 `yes`를 입력합니다. 이미 확인한 지문은 `-SshFingerprint`로 지정할 수 있습니다. 기본 포트는 22이며, 다른 포트는 `-Port`로 지정합니다.

비밀번호로 등록하면 아이디와 비밀번호를 입력하는 창이 뜹니다. 키로 등록할 때 `-UserName`을 생략하면 아이디를 입력하라는 메시지가 나옵니다. 개인키에 암호가 없으면 암호 입력 단계에서 Enter를 누릅니다. 서버에는 짝이 되는 공개키가 등록돼 있어야 합니다.

## 프로필 관리

```powershell
Get-RemoteProfile
Get-RemoteProfile web01
Remove-RemoteProfile web01
```

비밀번호나 키를 바꾸려면 같은 별칭으로 `Set-RemoteProfile`을 다시 실행합니다. 같은 주소와 포트로 등록하면 기존 호스트 키 지문을 유지합니다. 접속 정보는 `%LOCALAPPDATA%\PowerRemote`에 저장됩니다. 비밀번호와 키 암호는 Windows DPAPI로 보호합니다. AI에 접속을 지시할 때는 명령과 별칭만 전달하면 됩니다.

## 배포 파일에서 불러오기

```powershell
Import-Module .\PowerRemote.psd1
```

동봉된 `PowerRemote.AskPass.exe`는 `AskPass.cs`를 Windows .NET Framework 컴파일러로 빌드한 파일입니다.

```powershell
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /optimize+ /target:exe /r:System.Security.dll /out:PowerRemote.AskPass.exe AskPass.cs
```
