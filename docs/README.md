# Using Anole

- [Connecting](#connecting)
- [Device](#device)
- [Slots](#slots)
- [Read](#read)
- [Saved cards](#saved-cards)
- [Write](#write)
- [Tools](#tools)
- [Plugins](#plugins)
- [Settings](#settings)

To build and install the app, see the [main README](../README.md#building).

On a phone the bottom bar has **Device**, **Slots**, **Cards** and **Read**. **Write Card**, **Tools**, **Plugins** and **Settings** are under **More**. On wider screens they are all in a side rail.

## Connecting

Plug the Chameleon in with a USB data cable, or wake it and turn Bluetooth on, then tap it in the list. Tap **Scan for devices** if it has not appeared. If Bluetooth pairing asks for a password, the default is 123456.

Without a Chameleon you can look around using **Settings → Developer → Demo device**. Nothing done with the demo device is saved to hardware, and you must turn it off before connecting a real one.

## Device

![The Device screen](../screenshots/device.png) ![The Device screen in the dark theme](../screenshots/device-dark.png)

- The top card shows how you are connected and the battery level. The button in the title bar disconnects.
- **Emulator / Reader** sets the mode. In Emulator mode the Chameleon acts as a card; in Reader mode it reads cards.
- The arrows change the active slot.
- **Device settings** opens the page below.
- The firmware card shows the installed version; its button checks for updates.

### Device settings

![Device settings](../screenshots/device-settings.png)

- **Buttons:** what a short or long press of A and B does.
- **Light animations:** the style, and how long the Chameleon stays awake after a button press (5 to 60 seconds).
- **Bluetooth:** whether a PIN is needed to pair.
- **Firmware:** install the latest version or one from a file, or restart in update mode.
- **Reset:** reset the device settings, or do a factory reset.

## Slots

![The Slots screen](../screenshots/slots.png) ![Confirming before a card is replaced](../screenshots/slot-replace.png)

The Chameleon has eight slots, each with room for one NFC (HF) card and one 125 kHz (LF) card.

- **Use** makes a slot the active one.
- **Load card** copies one of your saved cards into the slot and makes it active. If the slot already holds a card of that kind, you are asked before it is overwritten.
- The sliders button opens the slot's own page (below).

### A slot's page

![The page for one slot](../screenshots/slot-settings.png)

Opening the page does not change which slot is active; **Use this slot** does. The NFC and 125 kHz cards are listed separately, each with these actions:

- **Turned on:** whether the Chameleon presents this card when the slot is in use.
- **Name and card details:** see below.
- **Edit stored data:** edit the card's contents (MIFARE Classic and Ultralight).
- **Save a copy to my cards:** as a new card, over an existing saved card, or to a file.
- **Replace with a saved card** and **Remove from slot.**

An empty side offers **Load card**, which also makes the slot active.

### Name and card details

![How the card behaves, and reader data collection](../screenshots/slot-editor.png)

Nothing changes until you tap **Save**.

- **Card identity:** the name, type and ID numbers.
- **How it behaves** (MIFARE Classic and Ultralight): what happens when a reader writes to the card, and magic card behaviour. A write can be saved, refused, pretended (the reader is told it worked but nothing changes) or kept until the Chameleon sleeps or changes slot.
- **Reader data collected:** record the keys or passwords a reader tries. Turn it on, save, hold the Chameleon to the reader, then open this page again to recover keys or view passwords.

## Read

![A card that has been read](../screenshots/read.png)

1. Choose **NFC (13.56 MHz)** or **125 kHz**.
2. Hold the Chameleon against the card and tap **Read**, or **Continuous scan** to keep looking.
3. Save the result under a name.

**Details** shows the low-level values. For NFC cards, **Save ID only** keeps just the identifier. For MIFARE Classic cards, further steps find the card's keys (from built-in keys, your key lists or key recovery) and read its contents before saving.

The Chameleon Lite cannot read cards.

## Saved cards

![Saved cards](../screenshots/cards.png)

The **Cards** tab holds your saved cards and **Key lists** holds lists of MIFARE keys to try when reading.

- The **+** button adds a card or key list, or a folder.
- The upload button in the title bar imports one from a file.
- Each row's menu moves, edits, exports or deletes it.

## Write

![Writing a saved card to a blank card](../screenshots/write.png)

Writing copies a saved card onto a blank "magic" card or a T55xx tag.

1. Select the saved card.
2. Choose the type of blank card, or tap **Detect automatically**.
3. Write, holding the Chameleon still against the card.

Some magic cards can be written only once, so check the type first. Not every kind of saved card can be written.

## Tools

![The Tools screen](../screenshots/tools.png)

**Cards and keys**

- **Card balances:** read and change numbers stored on a MIFARE Classic card (see below).
- **Gen4 magic card setup:** configure an Ultimate (GTU) magic card.
- **Remove a T55xx password:** unlock a protected T55xx tag.
- **Download key lists:** get extra key lists from the internet.

**Signal analysis**

- **125 kHz signal capture:** record the raw signal from a tag or reader.
- **Record NFC traffic:** capture what a reader sends while the Chameleon acts as a card.
- **Test a card key:** log in to a MIFARE Classic card with a known key and see the exchange. See [HF tools](hf-tools.md).

**Advanced** holds raw card and device commands and T55xx block writing. These can damage a card or device if misused.

### Card balances

![Values found on a card](../screenshots/card-balances.png)

Some cards, such as laundry or vending cards, keep a balance or counter on the card itself.

1. Tap **Scan card** with the card held to the Chameleon.
2. Tap **Find keys**, adding one of your key lists if the built-in keys are not enough.
3. Pick a value under **Values on this card**, then add to it, subtract from it, set it, or copy it to another block.

**All blocks** shows the whole card sector by sector. Changes are written to the card itself, so note the old value first. Only change cards you are allowed to.

## Plugins

Plugins are Lua scripts that add features. Only run ones you trust, as they can change your cards and device. See [Lua plugins](plugins.md).

## Settings

![The Settings screen](../screenshots/settings.png)

- **Appearance:** theme, colour and language.
- **Connection:** scanning for devices and connecting automatically.
- **Data:** confirm before deleting, [sync](../sync/README.md) between devices, and export or import your settings, as a file or a QR code.
- **About:** version, licenses and credits. The changelog and translation links belong to the original project.
- **Developer:** the demo device and debug mode.
