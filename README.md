# diary

```
rake server:run
```

```
mkdir -p ~/bin
chmod +x client/diary
ln -s "$PWD/client/diary" ~/bin/diary
echo 'export PATH="$HOME/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
diary --help
```