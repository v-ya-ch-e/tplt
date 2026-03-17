# tplt - Snippet Manager

A lightweight, shell-agnostic (Zsh/Bash) tool for managing and inserting code templates into your projects.

## Features

- **Organized Structure**: Keep your code snippets in a centralized folder.
- **Safety First**: Asks for confirmation before overwriting existing files (unless `-y` is used).
- **Listing**: Displays your template hierarchy as a tree, respecting `.tpltignore`.
- **Advanced Autocompletion**:
    - Supports incremental path navigation (e.g., `git` -> `python` -> `v1`).
    - Works for both Zsh and Bash.

## Installation

1.  Clone or save this repository to `~/Snippets` (or your preferred location). Don't forget to change `TPLT_REPO` variable in `tplt.sh`.
2.  Add the script to your shell configuration (`.zshrc` or `.bashrc`):

```bash
# In ~/.zshrc or ~/.bashrc
source ~/Snippets/tplt.sh
```

3.  Reload your shell: `source ~/.zshrc`

### Windows Installation

### Windows Installation

### Windows Installation
You can use the PowerShell version `tplt.ps1` for a native experience.

1.  Save `tplt.ps1` to your snippets folder (e.g., `C:\Users\You\Snippets\`).
2.  Add a function to your PowerShell profile (`code $PROFILE`):

```powershell
function tplt {
    & "C:\Users\You\Snippets\tplt.ps1" @args
}
$env:TPLT_REPO = "C:\Users\You\Snippets"
```
3.  Restart PowerShell.

Alternatively, you can run the `.sh` script using **Git Bash** or **WSL**.

## Usage

### 1. List Templates
View all available templates in a tree structure:
```bash
tplt list
```

### 2. Add Template
Copy a template to your current directory:
```bash
tplt add <path> [-y]
```

Example:
```bash
tplt add git/python/v1
```
or
```bash
tplt add git python v1
```
This will copy contents from `~/Snippets/git/python/v1` to your current folder.

**Options:**
- `-y`: Auto-approve overwrites.

### 3. Create Template
Create a new template from your current directory:
```bash
tplt create <path> [-y]
```

Example:
```bash
cd my-cool-project
tplt create web/react/starter
```
or
```bash
cd my-cool-project
tplt create web react starter
```
This will:
1. Copy contents of current dir to `~/Snippets/web/react/starter`.
2. Automatically commit and push changes to the snippets git repo.

**Important:**
- **Nesting Prevention**: You cannot create a template inside an existing template folder.
- **Local .tpltignore**: Create a `.tpltignore` file in your source folder to exclude specific files (e.g., `*.log`, `secrets.txt`). The ignore file itself is never copied.
- **Safety Checks**:
    - Warns if `.tpltignore` is missing (to prevent accidental junk copying).
    - Warns if destination already exists.
    - Use `-y` to skip **all** these warnings/confirmations.

### 4. Delete Template
Delete a template from the repository and push changes to git:
```bash
tplt delete <path> [-y]
```
This is permanent and cannot be undone via CLI (though git history will save you).

### 5. Sync
Pull the latest changes if your snippets are a git repository:
```bash
tplt sync
```

## Configuration

### Ignoring Folders
Create a `.tpltignore` file in your snippets root to hide specific folders from the list.

**Example `~/Snippets/.tpltignore`:**
```text
.git
.idea
drafts
legacy
```
