# logi_mysz_klawiatura_smart_switch

Skrypty dla Windows, które przełączają mysz Logitech razem z klawiaturą między komputerami (Easy-Switch), bez Logi Flow.

## Po co to

Klawisze Easy-Switch 1/2/3 przełączają tylko klawiaturę. Logi Options+ (Enhanced Easy-Switch) potrafi wysłać mysz za klawiaturą, ale polecenie może wydać tylko komputer, z którym mysz jest w danej chwili połączona. Jeśli na drugim komputerze nie ma Options+, mysz tam zostaje.

`mysz-wraca.ps1` działa na tym drugim komputerze i wysyła mysz tam, dokąd przechodzi klawiatura.

## Stan

Projekt eksperymentalny, sprawdzany na MX Keys S, MX Master 3S i donglu Logi Bolt (`046D:C548`) w Windows 11.

| Co | Stan |
|---|---|
| Odczyt urządzeń i kanałów przez dongle Bolt | działa |
| `mysz-wraca.ps1` przez Bluetooth | działa (sprawdzone przed usunięciem komunikatów) |
| Kod z `mysz-wraca.ps1` przez dongle Bolt (kopia testowa) | działa, kanały 1 i 2 |
| `easyswitch.py` (mysz za klawiaturą) | uruchamia się, przełączenie niepotwierdzone |

## mysz-wraca.ps1

Windows PowerShell 5.1. Niczego nie instaluje i nie wymaga uprawnień administratora. Klawiatura MX Keys S i mysz MX Master 3S muszą być sparowane z tym komputerem przez Bluetooth.

```powershell
.\mysz-wraca.ps1
```

Zostaw okno otwarte. Skrypt niczego nie wypisuje. Napisz coś na klawiaturze i porusz myszą, a po paru sekundach klawisze Easy-Switch 1/2/3 przełączają też mysz. Na każdym kanale mysz powinna mieć sparowany ten sam komputer co klawiatura.

Skrypt reaguje na numer kanału, który klawiatura ogłasza tuż przed przełączeniem, a nie na samo rozłączenie. Uśpienie klawiatury nie powinno więc przełączać myszy.

Jeśli pojawi się błąd, że typ `Logi` już istnieje, uruchom skrypt w nowym oknie PowerShella.

### Bez okna

`mysz-wraca.vbs` w tym samym folderze uruchamia skrypt w tle. Kliknij go dwukrotnie, tylko raz: każde kliknięcie dodaje kolejną kopię. Zatrzymanie:

```powershell
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object CommandLine -match 'mysz-wraca\.ps1' | ForEach-Object { Stop-Process -Id $_.ProcessId }
```

Na komputerze firmowym upewnij się najpierw, że zasady pozwalają uruchamiać własne skrypty.

## Skrypty w Pythonie

Python 3.8+, bez dodatkowych bibliotek. Wymagają dongla Logi Bolt.

| Plik | Co robi |
|---|---|
| `boltlib.py` | komunikacja HID++ z donglem |
| `kanaly.py` | pokazuje komputery zapisane na kanałach (tylko odczyt) |
| `sprawdz.py` | pokazuje urządzenia, aktywny kanał i klawisze Easy-Switch (tylko odczyt) |
| `stan.py` | pokazuje, czy klawiatura powiadamia o klawiszach Easy-Switch (tylko odczyt) |
| `easyswitch.py` | wysyła mysz za klawiaturą; skrót Ctrl+Alt+Shift+1/2 przełącza obie |

Jeśli na komputerze działa Options+ z włączonym Enhanced Easy-Switch, `easyswitch.py` nie jest potrzebny.

## Jak to działa

Skrypty wysyłają komunikaty HID++ 2.0. Mysz zmienia kanał przez funkcję `0x1814` (Change Host). Tą samą funkcją klawiatura ogłasza, z którego kanału na który przechodzi. Nazwy komputerów odczytuje się przez `0x1815` (Hosts Info). Otwierany jest tylko kanał sterujący urządzenia, więc skrypty nie widzą pisanego tekstu.

Projekt nie jest powiązany z firmą Logitech.

## Licencja

[MIT](LICENSE)
