echo "Starting to Push"
git add .
git commit -m "Pusher push"
git push origin main 
$USER = git config --local user.name
echo "Pushed successfully using user: $USER"