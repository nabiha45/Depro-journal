#include <bits/stdc++.h>

using namespace std;

#define fastio()                      \
    ios_base::sync_with_stdio(false); \
    cin.tie(NULL);                    \
    cout.tie(NULL)

int main()
{

    fastio();

    int tc;
    cin >> tc;
    while (tc--)
    {

        int n, m;
        cin >> n >> m;

        string a, b;
        cin >> a >> b;

        b += "six";

        vector<int> pc(255, 0), qc(255, 0);

        for (auto &z : a)
            pc[z]++;
        for (auto &z : b)
            qc[z] = 1;

        if (pc == qc)
            cout << "YES\n";
        else
            cout << "NO\n";
    }
}
