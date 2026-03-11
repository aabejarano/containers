# escape=`
#=================================================================
# STAGE – Install the JDK
#  Downloads Amazon Corretto 17 directly from corretto.aws
#=================================================================
FROM mcr.microsoft.com/windows/servercore:ltsc2022 AS java_installer
SHELL ["powershell", "-Command"]

WORKDIR "C:\\temp"
ENV JAVA_HOME="C:\\Java\\jdk17.0.18_9"

RUN Invoke-WebRequest `
        -Uri "https://corretto.aws/downloads/resources/17.0.18.9.1/amazon-corretto-17.0.18.9.1-windows-x64.msi" `
        -OutFile "amazon-corretto-17.0.18.9.1-windows-x64.msi" `
        -UseBasicParsing; `
    Start-Process msiexec.exe -Wait `
        -ArgumentList '/i', 'amazon-corretto-17.0.18.9.1-windows-x64.msi', '/qn', "INSTALLDIR=$env:JAVA_HOME"; `
    [System.Environment]::SetEnvironmentVariable('JAVA_HOME', $env:JAVA_HOME, 'Machine'); `
    [System.Environment]::SetEnvironmentVariable('PATH', "$env:PATH;$env:JAVA_HOME\bin", 'Machine'); `
    Remove-Item -Force amazon-corretto-17.0.18.9.1-windows-x64.msi

#=================================================================
# STAGE – Install Inno Setup 6
#  Downloads the official installer from files.jrsoftware.org
#=================================================================
FROM mcr.microsoft.com/windows/servercore:ltsc2022 AS inno_installer
SHELL ["powershell", "-Command"]

WORKDIR "C:\\temp"

RUN Invoke-WebRequest `
        -Uri "https://files.jrsoftware.org/is/6/innosetup-6.7.0.exe" `
        -OutFile "innosetup-6.7.0.exe" `
        -UseBasicParsing; `
    Start-Process -Wait -FilePath '.\innosetup-6.7.0.exe' `
        -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART'; `
    [System.Environment]::SetEnvironmentVariable( `
        'PATH', "$env:PATH;C:\Program Files (x86)\Inno Setup 6", 'Machine'); `
    Remove-Item -Force innosetup-6.7.0.exe

#=================================================================
# STAGE – Install Git, Maven, SVN, zip via Chocolatey
#  (already downloads everything from the internet)
#=================================================================
FROM mcr.microsoft.com/windows/servercore:ltsc2022 AS ant_installer
SHELL ["powershell", "-Command"]

RUN Set-ExecutionPolicy Bypass -Scope Process -Force; `
    [System.Net.ServicePointManager]::SecurityProtocol = `
        [System.Net.ServicePointManager]::SecurityProtocol -bor 3072; `
    iex ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))

RUN choco install git    -y
RUN choco install maven  -y
RUN choco install svn    -y
RUN choco install zip    -y

#=================================================================
# STAGE – Install Ivy
#  Downloads the binary-with-deps archive from the Apache archive
#=================================================================
FROM mcr.microsoft.com/windows/servercore:ltsc2022 AS ivy_installer
SHELL ["powershell", "-Command"]

WORKDIR "C:\\temp"

RUN Invoke-WebRequest `
        -Uri "https://archive.apache.org/dist/ant/ivy/2.5.0/apache-ivy-2.5.0-bin-with-deps.zip" `
        -OutFile "apache-ivy-2.5.0-bin-with-deps.zip" `
        -UseBasicParsing; `
    Expand-Archive -Path C:\temp\apache-ivy-2.5.0-bin-with-deps.zip -DestinationPath C:\; `
    Remove-Item -Force C:\temp\apache-ivy-2.5.0-bin-with-deps.zip

#=================================================================
# STAGE – Install Install4j 6.1.6
#  Downloads the Windows x64 installer from ej-technologies
#=================================================================
FROM mcr.microsoft.com/windows/servercore:ltsc2022 AS install4j_installer
SHELL ["powershell", "-Command"]

WORKDIR "C:\\temp"

RUN Invoke-WebRequest `
        -Uri "https://download.ej-technologies.com/install4j/install4j_windows-x64_6_1_6.exe" `
        -OutFile "install4j_windows-x64_6_1_6.exe" `
        -UseBasicParsing; `
    Start-Process -Wait -FilePath '.\install4j_windows-x64_6_1_6.exe' `
        -ArgumentList '-q', '-dir', 'C:\Program Files\install4j6'; `
    Remove-Item -Force install4j_windows-x64_6_1_6.exe

#=================================================================
# FINAL IMAGE – bring all runtimes together
#=================================================================
FROM mcr.microsoft.com/windows/servercore:ltsc2022 AS final
SHELL ["powershell", "-Command"]

WORKDIR "C:\\temp"

# ------------------------------------------------------------------
# Download the Visual Studio 2017 Community bootstrapper and a
# VSConfig that selects the workloads you need.
#
# NOTE: Replace the components list below with your actual workloads.
#       Run  `vs_community.exe --layout . --lang en-US`  locally to
#       generate a VSConfig from an existing installation.
# ------------------------------------------------------------------
RUN Invoke-WebRequest `
        -Uri "https://aka.ms/vs/15/release/vs_community.exe" `
        -OutFile "vs_community.exe" `
        -UseBasicParsing

# Inline the VS workload configuration (edit components to match your needs)
RUN Set-Content -Path "C:\\temp\\VSConfig.json" -Value '{ `
  "version": "1.0", `
  "components": [ `
    "Microsoft.VisualStudio.Workload.NativeDesktop", `
    "Microsoft.VisualStudio.Component.VC.140", `
    "Microsoft.VisualStudio.Component.Windows10SDK.19041", `
    "Microsoft.VisualStudio.Component.VC.Tools.x86.x64" `
  ] `
}'

RUN Start-Process -Wait -FilePath 'C:\\temp\\vs_community.exe' `
        -ArgumentList '--quiet', '--wait', '--norestart', `
                      '--config', 'C:\\temp\\VSConfig.json', `
                      '--installPath', 'C:\\Program Files (x86)\\Microsoft Visual Studio\\2017\\Community'; `
    Remove-Item -Force C:\temp\vs_community.exe; `
    Remove-Item -Force C:\temp\VSConfig.json

# Download and silently install the VS 2015-2022 C++ Redistributable
ADD https://aka.ms/vs/17/release/vc_redist.x64.exe C:\\temp\\vc_redist.x64.exe
RUN Start-Process -Wait -FilePath 'C:\\temp\\vc_redist.x64.exe' `
        -ArgumentList '/install', '/quiet', '/norestart'; `
    if ($LASTEXITCODE -ne 0) { Write-Error 'Failed to install VC++ Redist' }; `
    Remove-Item -Force C:\temp\vc_redist.x64.exe

#--- Copy runtimes assembled in earlier stages ---
COPY --from=java_installer   ["C:\\Java\\jdk17.0.18_9",                                   "C:\\Java"]
COPY --from=inno_installer   ["C:\\Program Files (x86)\\Inno Setup 6",                    "C:\\Program Files\\Inno Setup 6"]
COPY --from=ant_installer    ["C:\\ProgramData\\chocolatey\\lib\\maven\\apache-maven-3.9.12", "C:\\Program Files\\maven"]
COPY --from=ant_installer    ["C:\\Program Files (x86)\\Subversion",                      "C:\\Program Files (x86)\\Subversion"]
COPY --from=ant_installer    ["C:\\Program Files\\Git",                                   "C:\\Program Files\\Git"]
COPY --from=ivy_installer    ["C:\\apache-ivy-2.5.0",                                     "C:\\ivy"]
COPY --from=install4j_installer ["C:\\Program Files\\install4j6",                         "C:\\Program Files\\install4j6"]

#--- Environment variables ---
ENV VS_MSVC_TOOLS_PATH="C:\\Program Files\\Microsoft Visual Studio\\2022\\Community\\VC\\Tools\\MSVC\\14.38.33130\\bin\\Hostx64\\x64"
ENV VS_BUILD_TOOLS_PATH="C:\\Program Files\\Microsoft Visual Studio\\2022\\Community\\MSBuild\\Current\\Bin"
ENV MSVCPATH="14.16.27023"
ENV WKPATH="10.0.19041.0"
ENV JAVA_HOME="C:\\Java"
ENV MAVEN_HOME="C:\\Program Files\\maven"
ENV SVN_HOME="C:\\Program Files (x86)\\Subversion"
ENV IVY_HOME="C:\\ivy"
ENV INNO_HOME="C:\\Program Files\\Inno Setup 6"
ENV ANT_OPTS="-Xms512m -Xmx2048m"
ENV _JAVA_OPTIONS="-Xms512m -Xmx2048m"

ENV PATH="C:\\Windows\\System32\\WindowsPowerShell\\v1.0;C:\\ProgramData\\chocolatey\\bin;${PATH};${JAVA_HOME}\\bin;${MAVEN_HOME}\\bin;${SVN_HOME}\\bin;C:\\Program Files\\Inno Setup 6;C:\\Program Files\\Git\\bin;C:\\Windows\\System32;C:\\Program Files\\install4j6\\bin;${IVY_HOME}\\bin"
