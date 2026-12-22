import pyperclip
import os
from datetime import datetime

def get_desktop_path():
    """Gets the user's desktop path."""
    return os.path.join(os.path.expanduser("~"), "Desktop")

def generate_filename(content):
    """Generates a filename from the clipboard content."""
    timestamp = datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
    sanitized_content = content.strip().split('\n')[0][:20].replace(' ', '_')
    sanitized_content = ''.join(c for c in sanitized_content if c.isalnum() or c == '_')
    return f"{sanitized_content or 'clipboard'}_{timestamp}.txt"

def save_clipboard_to_file():
    """Saves the clipboard content to a file on the desktop."""
    content = pyperclip.paste()
    if not content:
        print("No content on the clipboard.")
        return

    desktop_path = get_desktop_path()
    filename = generate_filename(content)
    filepath = os.path.join(desktop_path, filename)

    try:
        with open(filepath, 'w', encoding='utf-8') as f:
            f.write(content)
        print(f"Saved clipboard content to {filepath}")
    except Exception as e:
        print(f"Error saving file: {e}")

if __name__ == "__main__":
    save_clipboard_to_file()
