# logi_mysz_klawiatura_smart_switch

Skrypty dla Windows, które przełączają mysz Logitech razem z klawiaturą między komputerami (Easy-Switch), bez Logi Flow.

## Po co to

Klawisze Easy-Switch 1/2/3 przełączają tylko klawiaturę. Logi Options+ (Enhanced Easy-Switch) potrafi wysłać mysz za klawiaturą, ale polecenie może wydać tylko komputer, z którym mysz jest w danej chwili połączona. Jeśli na drugim komputerze nie ma Options+, mysz tam zostaje.

`mysz-wraca.ps1` ma działać na tym drugim komputerze i odsyłać mysz z powrotem.

## Stan

Projekt eksperymentalny, sprawdzany na MX Keys S, MX Master 3S i donglu Logi Bolt (`046D:C548`) w Windows 11.

| Co | Stan |
|---|---|
| Odczyt urządzeń i kanałów przez dongle Bolt | działa |
| Przełączenie myszy na inny kanał przez dongle Bolt (`mysz-wraca.ps1 -Powrot`) | działa |
| Odczyt i przełączenie myszy przez Bluetooth (`mysz-wraca.ps1 -Powrot`) | działa |
| `mysz-wraca.ps1 -Pilnuj` (automatyczny powrót przez Bluetooth) | działa; dłuższa praca i uśpienie klawiatury niesprawdzone |
| `easyswitch.py` (mysz za klawiaturą) | uruchamia się, przełączenie niepotwierdzone |

## mysz-wraca.ps1

Jeden plik, Windows PowerShell 5.1. Niczego nie instaluje i nie wymaga uprawnień administratora.

```powershell
.\mysz-wraca.ps1                    # tylko sprawdza, niczego nie zmienia
.\mysz-wraca.ps1 -Powrot            # od razu odsyła mysz na kanał 3
.\mysz-wraca.ps1 -Powrot -Kanal 1   # to samo, na wybrany kanał
.\mysz-wraca.ps1 -Pilnuj            # odsyła mysz, gdy klawiatura Bluetooth się rozłączy
```

Skrypt widzi tylko rozłączenie klawiatury, a nie wciśnięty klawisz. Odeśle więc mysz także wtedy, gdy klawiatura zaśnie, wyłączy się albo przejdzie na inny kanał.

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

Skrypty wysyłają komunikaty HID++ 2.0. Mysz zmienia kanał przez funkcję `0x1814` (Change Host), a nazwy komputerów odczytuje się przez `0x1815` (Hosts Info). Otwierany jest tylko kanał sterujący urządzenia, więc skrypty nie widzą pisanego tekstu.

Projekt nie jest powiązany z firmą Logitech.

## Licencja

[MIT](LICENSE)
