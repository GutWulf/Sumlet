# Sumlet

![Sumlet](previews/Icon.png)

A lightweight menu bar calculator for Apple Silicon Macs on macOS 13 or later. Write calculations alongside notes and get live answers. Sumlet uses native AppKit and a Rust engine.

**[Download Sumlet for Apple Silicon](https://github.com/GutWulf/Sumlet/releases/latest/download/Sumlet-arm64.zip)** · [Release notes](https://github.com/GutWulf/Sumlet/releases/latest) · [Security](SECURITY.md)

![Sumlet in light mode](previews/Sumlet.png)

[Dark mode preview](previews/Sumlet-dark.png)

## Install

1. Download the ZIP, extract it, then move **Sumlet.app** to a writable Applications folder. Use `~/Applications` if you lack write access to the shared folder.
2. The app is ad-hoc signed and has no Apple notarization. Read the [first-install guidance](SECURITY.md) before opening it. If macOS blocks an app you have verified and trust, follow [Apple’s instructions](https://support.apple.com/en-us/102445). Keep Gatekeeper enabled.
3. Open Sumlet and click the sigma with a dot in the menu bar. There is no Dock icon.

## Updates

Opening the notebook checks GitHub Releases at most once every 24 hours. A blue dot beside **…** signals a new release. A red currency warning takes priority. Choose **Update to … & Restart** to install. Sumlet saves your notebooks first.

Use **… → Updates** or right-click the menu bar symbol to check manually, turn off daily checks or opt into **Install When Hidden**. Automatic installation is off by default. When enabled, Sumlet waits until the notebook is hidden and checks again before restarting. No updater daemon runs in the background. Update packages are verified against a pinned Ed25519 public key. See [how updates work](SECURITY.md).

## Everyday use

- Edit any of the starter lines. Each result updates as you type. Open **… → Examples** to insert a working expression at the end of the notebook.
- Results use a decimal comma, nonbreaking spaces between groups of digits and a trailing currency symbol, as in `1 234,56 €`. Click an answer or press **⌘ Return** on its line to copy the formatted result. Use **ans** in a calculation to keep the previous answer's precision.
- Use the pin to keep the panel open across apps. **Esc** or **⌘ W** hides it. Right-click the menu bar symbol to quit.
- Drag the empty area at the top to move Sumlet. Drag any window edge or corner to resize it. The window remembers its size across app launches and Mac restarts. On launch it opens near the menu bar icon.
- Click the notebook name to edit it in place. Press **Return** to save or **Esc** to cancel. Click the chevron beside the name to switch notebooks.
- Use **… → New Notebook** or **⌘ N** to start a new one. **… → Delete Notebook** asks for confirmation. Deleting the last one leaves a new blank notebook.
- Choose **… → Clear Notebook** to start fresh. **⌘ Z** undoes edits in the current notebook. Switching notebooks clears undo history. Text and notebook names are saved locally in macOS preferences as plain text. Avoid storing secrets here.
- Use **… → Launch at Login** to toggle automatic startup. The same control is available by right-clicking the menu bar icon. If macOS requests approval, the control opens Login Items in System Settings.

## Expressions

Write a heading or a note on its own line to leave the result column empty. Include labels in a calculation in any language. Sumlet recognizes numbers, variables, currencies, units and supported English and Russian phrases. It skips unrecognized words. Keep operators between amounts. For example, `Кредиты 300 000 + 500 000 RUB` gives `800 000,00 ₽`.

![Annotated calculations](previews/Notes.png)

| Try typing | Meaning |
| --- | --- |
| `(80 + 20) / 4`, `2^10`, `sqrt(81)`, `5!` | Arithmetic, powers, roots and factorials |
| `price = €120` followed by `20% off price` | Assign a variable and apply a discount |
| `$60 with a 15% tip`, `€40 + 21% VAT` | Increase a price by a percentage |
| `45 is what % of 180` | Find a percentage |
| `1 800.5 - 50`, `10 800,5 - 35` | Spaces group thousands with either decimal separator |
| `500 USD - 20% in rub` | Apply a discount and convert the result to Russian rubles |
| `10 000 eur 5% for 3 years` | Final balance of 11 576,25 € with annual compounding |
| `$100 in EUR`, `€20 + £10`, `USD to JPY` | Convert and combine currencies |
| `2h 45min in minutes`, `5 miles in km`, `72 °F to °C` | Convert compatible units |
| `today + 2 weeks`, `days until 2030-01-01`, `Jan 31 2028 + 1 month` | Gregorian calendar math with end-of-month handling |
| `from 10pm to 1:30am`, `now + 45 min` | Overnight intervals and local clock math |
| `car credit 50 000 EUR at 2,5% for 5 years monthly` | 887,37 € per month |
| `car credit 50 000 EUR at 2,5% for 5 years total` | 53 242,08 € repaid over five years |
| `mortgage $300k at 6% for 30 years monthly` | Monthly principal and interest |
| `loan €15k at 5% for 48 months` | Total repayment, including interest |
| `cost €15k at 5% for 48 months` | Total loan interest |
| `interest €10k at 4% for 2 years` | Simple interest earned |
| `savings €10k at 4% for 2 years` | Final balance with monthly compounding |

Use letters and underscores for variable names. Prefix a line with `#` for a comment. A label such as `Coffee: €4` counts toward the next `sum` or `average`. Put a blank line before a new group. Use compatible values within each group. Trigonometric functions take radians. Both `1,234.56` and `1.234,56` work. A single comma followed by three digits usually groups thousands.

## Формулы на русском

В меню **… → Examples → По-русски** можно выбрать готовый пример. Русские и английские команды можно использовать в одной строке.

| Пример | Что получится |
| --- | --- |
| `(1 500 000 руб под 12% на год) - 1 500 000 - 13%` | 156 600,00 ₽ после вычета 13% из дохода |
| `вклад 10 000 евро под 5% на 3 года` | 11 576,25 € с ежегодной капитализацией |
| `вклад 10 000 евро под 5% на 3 года с ежемесячной капитализацией` | 11 614,72 € |
| `кредит 50 000 евро под 2,5% на 5 лет ежемесячно` | 887,37 € / мес |
| `ипотека 3 млн рублей на 15 лет под 8% годовых` | Сумма всех платежей. Для одного платежа добавьте `в месяц` |
| `переплата 1000 долларов под 6% на 12 месяцев` | 32,80 $ |
| `500 юсд - 20% в рубли` | Перевод в рубли после вычета 20% |
| `45 это сколько процентов от 180` | 25 % |
| `200 руб со скидкой 15%` | 170,00 ₽ |
| `корень из 81 плюс 3 в степени 2` | 18 |
| `сегодня + 2 недели`, `дней до 1 января 2030` | Дата или количество дней |
| `с 22:00 до 01:30`, `2 часа 45 минут в минутах` | 3,5 ч и 165 мин |
| `5 км в метры`, `1 ГиБ в МиБ` | 5 000 м и 1 024 МиБ |

Можно задать переменную, например `цена = 1200 руб`, и на следующей строке написать `цена минус 10%`. Команда `ответ` использует предыдущий результат. Команды `сумма` и `среднее` работают с группой строк до пустой строки.

## Rates and accuracy

Open **… → Refresh Rates** to update manually. The menu shows the reference dates for the [ECB feed](https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml) and the [Frankfurter EUR/RUB feed](https://api.frankfurter.dev/v2/rates?base=EUR&quotes=RUB). RUB conversions use the euro as the intermediate currency. The two dates can differ. These are daily reference rates and your bank's quotes and fees may differ.

Opening or editing checks for new data once an hour at most after a successful refresh. Each feed has an independent cache and bundled snapshot. A red dot appears beside **…** if either update fails. Click the retry action in that menu or interact with the notebook after five minutes to retry. Sumlet contacts the two public rate feeds and GitHub for updates. Notebook text stays on your Mac.

For `credit`, `loan`, `mortgage` and `payment`, Sumlet shows total repayment by default. Append `monthly` for one installment or `total` for the whole term. Sumlet calculates the total before rounding the displayed payment to cents. Use `cost` to see only the interest charged.

The shorthand `10 000 eur 5% for 3 years` compounds once a year. For monthly compounding use `savings 10 000 eur 5% for 3 years`. The loan calculation uses the [fixed-payment amortization formula](https://oyc.yale.edu/sites/default/files/Econ%20252%20Spring%202011%20Problem%20Set%204%20Solution.pdf#page=3) with a nominal annual rate divided by 12, end-of-month payments, and no fees, insurance, taxes or extra payments. Finance results are estimates. The engine uses 64-bit floating point. Calendar and clock values update when the sheet is evaluated. Clock intervals use wall time without daylight-saving adjustments.

## Development

[Release measurements and leak checks](RELEASE-TEST.md) cover Sumlet 1.4.1 on Apple Silicon. The build uses Python 3 and its standard library to recompress the icon losslessly.

The native AppKit interface links a Rust static library with no third-party crates. The editor and currency service load on first use. Building requires an Apple Silicon Mac with Apple's Command Line Tools, Python 3 and current stable Rust. Only **Sumlet.app** is needed to run it. Local builds use the upstream update feed by default. Disable daily checks for a modified build. See [release instructions](RELEASING.md) to publish a separate fork.

```sh
./build.sh
open Sumlet.app
```

To test, run the following from the project directory. The test app has separate preferences, checks every example, tests clear and undo, captures window previews under `build/`, and exits. The profile run skips preview capture.

```sh
./build.sh test
build/Test.app/Contents/MacOS/Sumlet
build/Test.app/Contents/MacOS/Sumlet --restore
build/Test.app/Contents/MacOS/Sumlet --profile
build/Test.app/Contents/MacOS/Sumlet --bench
build/Test.app/Contents/MacOS/Sumlet --soak
build/Test.app/Contents/MacOS/Sumlet --stress
build/Test.app/Contents/MacOS/Sumlet --network
build/Test.app/Contents/MacOS/Sumlet --memory --long --network --live-updates
leaks -quiet -atExit -- build/Test.app/Contents/MacOS/Sumlet --baseline
leaks -quiet -atExit -- build/Test.app/Contents/MacOS/Sumlet --soak
leaks -quiet -atExit -- build/Test.app/Contents/MacOS/Sumlet --stress
clang -O2 -I mac tools/bridge_stress.c build/target/release/libsumlet.a -o build/bridge
leaks -quiet -atExit -- build/bridge
```

`--bench` times editing and drawing. `--soak` verifies deferred saving after 1,000 edits. `--stress` exercises notebook and panel lifecycles. `--network` requests both public exchange rate feeds. The standalone bridge test runs 100,000 evaluations without AppKit. Compare AppKit leak stacks with the menu-only baseline.

The memory test measures the entire process at launch and after opening, editing, hiding and reopening a 716 × 502 point notebook. It checks selection, undo, window size and scroll position. Use `--long` to scroll through a longer notebook or `--no-resize` to isolate editing. The optional `--live-updates` flag enables the signed GitHub release check in the test app. Compare runs at the same display scale and with the same network settings.
