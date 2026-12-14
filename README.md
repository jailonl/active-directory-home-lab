# Active Directory Home Lab

I built this lab to get hands-on practice with the kind of work done on a help desk and in a SOC. It's a small Windows domain running in VirtualBox with a ticketing system for handling user issues and a SIEM for catching attacks run from a Kali machine.

Status: Parts 1 through 3 are done. Part 4 (help desk tickets) is in progress. I'm updating this as I finish each part.

## What's in the lab

| VM | OS | Role | IP |
|----|----|------|----|
| DC01 | Windows Server 2022 | Domain controller, DNS, DHCP | 192.168.50.10 |
| CLIENT01 | Windows 11 Enterprise | Domain-joined workstation | DHCP |
| SRV-UBUNTU | Ubuntu Server 24.04 | osTicket and Wazuh | 192.168.50.20 |
| KALI | Kali Linux | Attacker | 192.168.50.30 |

Domain: `jlab.local`
Network: VirtualBox NAT network, 192.168.50.0/24

<!-- TODO: network diagram -> screenshots/diagram.png, then add: ![Network diagram](screenshots/diagram.png) -->

## Tools and skills

Windows Server 2022, Windows 11, Active Directory, Group Policy, DNS, DHCP, PowerShell, VirtualBox

In progress: osTicket, Wazuh, Kali Linux, Nmap, Hydra

## 1. Domain controller

Installed Windows Server 2022 with the Desktop Experience, gave it a static IP of 192.168.50.10, and renamed it DC01.

![Server Manager](screenshots/server-manager.png)
![Static IP and hostname](screenshots/local-server.png)

Then I installed AD DS and promoted it to a domain controller for a new forest, `jlab.local`.

![Active Directory Users and Computers](screenshots/ad-users-and-computers.png)

Last, I set up DHCP on the DC to hand out addresses from .100 to .200. The scope also gives out the router, the DC as the DNS server, and the domain name, so clients can find the domain without any manual setup.

![DHCP scope options](screenshots/dhcp-scope.png)

## 2. Users, OUs, and Group Policy

I put everything under one top-level OU called `JLab` so it's separate from the built-in containers:

```
JLab
├── Computers
├── Groups
└── Users
    ├── Finance
    ├── HR
    ├── IT
    ├── Marketing
    └── Sales
```

Then I wrote a PowerShell script ([scripts/create-users.ps1](scripts/create-users.ps1)) that reads a CSV of employees ([scripts/users.csv](scripts/users.csv)) and for each one:

- creates the department OU if it doesn't exist yet
- creates a security group for the department (`GRP-IT`, `GRP-HR`, and so on)
- creates the user with a first initial + last name username (Marcus Reed becomes `mreed`), sets their title and department, and forces a password change at first login
- adds them to their department group

It skips anyone who already exists, so it's safe to run more than once.

![Script output](screenshots/script-output.png)
![OU structure](screenshots/ou-structure.png)

### Account lockout policy

In the Default Domain Policy I set accounts to lock after 5 failed logins. They stay locked for 30 minutes, and the failed login counter resets after 30 minutes. This has to go in the Default Domain Policy because lockout settings for domain accounts are only read from a GPO linked at the domain level.

![Account lockout policy](screenshots/lockout-policy.png)

### Help desk delegation

A help desk tech shouldn't need to be a Domain Admin just to reset a password. I made a `GRP-HelpDesk` group, added Marcus Reed (the help desk technician) to it, and used the Delegation of Control Wizard on the `JLab\Users` OU to give that group only the right to reset passwords and force a password change at next logon.

![Delegation of control](screenshots/delegation.png)

The wizard's built-in task only covers password resets, not unlocking accounts. Unlocking means writing to the `lockoutTime` attribute, so I granted that separately with `dsacls`:

```powershell
dsacls 'OU=Users,OU=JLab,DC=jlab,DC=local' /I:S /G 'JLAB\GRP-HelpDesk:RPWP;lockoutTime;user'
```

## 3. Joining a client to the domain

CLIENT01 is a Windows 11 Enterprise VM using EFI, TPM 2.0, and Secure Boot. During setup I picked "Domain join instead" so it got a local admin account rather than a Microsoft account.

Before joining, I checked that it pulled everything from the DC's DHCP scope: an address in the .100 to .200 range, DC01 as both the DHCP and DNS server, and `jlab.local` as the DNS suffix.

![CLIENT01 ipconfig](screenshots/client-ipconfig.png)

Then I renamed it and joined it to the domain in one command, placing it directly in the `JLab\Computers` OU instead of the default Computers container:

```powershell
Add-Computer -DomainName jlab.local -NewName CLIENT01 -OUPath "OU=Computers,OU=JLab,DC=jlab,DC=local" -Credential JLAB\Administrator -Restart
```

After the reboot I logged in as a domain user (`knguyen`). Since the script set "change password at next logon," Windows made the user pick a new password on first login.

![Domain login on CLIENT01](screenshots/domain-login.png)

## 4. Help desk tickets (in progress)

<!-- TODO: one row per ticket -->
The plan is to set up osTicket on the Ubuntu server, then break things on purpose and work through them as tickets. osTicket isn't set up yet, but the first ticket scenario is underway.

| # | Issue | Cause | Fix |
|---|-------|-------|-----|
| 1 | User locked out | Too many failed logins hit the lockout policy | Unlocked the account as the help desk tech (`mreed`) using delegated rights, no Domain Admin needed |
| 2 | | | |
| 3 | | | |

### Ticket 1: locked out user

To test the lockout policy, I signed in to CLIENT01 as `amoreau` with the wrong password until Windows locked the account.

![Account locked out](screenshots/locked-out.png)

On the DC I confirmed the account was locked:

![Locked out on the DC](screenshots/dc-locked-check.png)

Then I logged in to CLIENT01 as `mreed`, the help desk technician. He's a normal domain user, not an admin. The only extra rights he has come from the `GRP-HelpDesk` delegation above. I installed the RSAT Active Directory tools on CLIENT01 and unlocked the account from his session:

```powershell
whoami
Unlock-ADAccount amoreau
Get-ADUser amoreau -Properties LockedOut | Select Name, LockedOut
```

![Account unlocked by help desk](screenshots/unlocked.png)

My first try failed with "Unlock-ADAccount is not recognized" because the terminal was opened before RSAT finished installing. Opening a new terminal fixed it.

## 5. Detecting attacks with Wazuh (in progress)

<!-- TODO -->
The plan is to install Wazuh on the Ubuntu server, put agents on DC01 and CLIENT01, then run attacks from Kali and see what shows up. Not started yet.

| Attack | Tool | What Wazuh saw |
|--------|------|----------------|
| Port scan | Nmap | In progress |
| Password brute force | Hydra | In progress |

## Problems I ran into

**Installed the wrong edition of Server 2022.** The first time through I picked the default option in the installer, which is Server Core (no desktop). I only noticed when it booted to a command prompt instead of Server Manager. I wiped it and reinstalled with the Desktop Experience option.

**DC01 hung at a black screen on boot.** With EFI firmware turned on, the VM never got past a black screen. The VirtualBox log showed it stuck in firmware with a 0x0 display. The cause was Hyper-V running on my host. VirtualBox was running on top of it instead of using VT-x directly, and EFI didn't handle that well. Switching the VM to BIOS firmware got the installer to boot.

**DC01 kept freezing.** Even after it booted, the DC was slow and froze a few times. The VBox log showed timer catch-up lag and disk controller resets, the same Hyper-V problem. I turned off Memory Integrity (Core Isolation) and Hyper-V on the host, rebooted, and confirmed in the log that VirtualBox was now using VT-x with nested paging. After that everything ran normally, and CLIENT01 could use EFI, TPM, and Secure Boot like a real Windows 11 machine needs.

**The user creation script broke on the CSV.** I pasted the CSV into Notepad on the DC, and the commas got turned into tabs along the way, so `Import-Csv` read every line as one column. Fixing the delimiters and re-running the script worked. Since the script skips existing users, running it again was safe.

**The DC's clock was 2 hours off.** It defaulted to Pacific time. Time matters in a domain because Kerberos rejects logins if the client and DC clocks are more than 5 minutes apart, so I set it to Central before joining any clients.

**First boot after promotion looked stuck.** After promoting DC01, it sat on "Applying computer settings" for about 20 minutes. This is normal on the first boot of a new DC while it sets up AD and DNS, so I just waited it out.

**The help desk account couldn't unlock users.** The Delegation of Control Wizard only gives password reset rights, not unlock. I added the `lockoutTime` permission with `dsacls` (see Help desk delegation above).

**`Unlock-ADAccount` wasn't recognized.** The PowerShell window was opened before RSAT finished installing, so it didn't load the module. Opening a new window fixed it.

## What I'd add next

- A file server with share permissions
- Sysmon for more detailed endpoint logs
- PowerShell scripts for onboarding and offboarding users
